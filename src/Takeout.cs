using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace MediaOnlineExtractor
{
    /// <summary>
    /// Foto e video di un'esportazione di Google Takeout, letti direttamente dagli zip e ordinati in Anno\Mese.
    /// Date e nomi originali stanno in file JSON accanto alle foto, a volte in un altro zip della stessa esportazione.
    /// </summary>
    public sealed class Takeout
    {
        const string Parziale = ".takeout-part";

        static readonly HashSet<string> TipiVideo = Tipi("mp4 mov m4v avi mkv webm 3gp 3g2 mpg mpeg mpe mts m2ts m2t ts wmv asf flv divx vob mod tod insv 360 mp");
        static readonly HashSet<string> TipiFoto = Tipi("jpg jpeg jpe png gif bmp webp heic heif avif jxl tif tiff dng cr2 cr3 crw nef nrw arw srf sr2 orf rw2 raf pef srw rwl raw x3f gpr insp ico");
        static readonly HashSet<string> TipiAccessori = Tipi("json html");

        // la cartella delle foto ha il nome nella lingua dell'account: si riconosce dai JSON accanto alle foto, in ogni lingua
        static readonly Regex RxJsonFoto = new Regex(@"\.(jpe?g|heic|heif|png|gif|webp|mp4|mov|dng)(\.[a-z-]*)?(\(\d+\))?\.json$", RegexOptions.IgnoreCase);
        // senza nemmeno un JSON resta il nome, nelle lingue più comuni
        static readonly Regex RxCartellaFoto = new Regex("photo|foto|фото|zdj|写真|照片|相片|フォト|포토|사진", RegexOptions.IgnoreCase);
        static readonly Regex RxAnno = new Regex(@"(?<!\d)((?:18|19|20)\d\d)(?!\d)");
        static readonly Regex RxNumerato = new Regex(@"^(.+)(\(\d+\))(\.[^.]*)?$");
        static readonly Regex RxModificata = new Regex(@"^(.+)-[^-]+?(\(\d+\))?(\.[^.]+)$"); // IMG-modificato.jpg, in ogni lingua
        static readonly Regex RxParte = new Regex(@"^(takeout-.+)-(\d{3})(?: ?\(\d+\))?\.zip$", RegexOptions.IgnoreCase);
        static readonly Regex RxRiservato = new Regex(@"^(con|prn|aux|nul|com\d|lpt\d)(\.|$)", RegexOptions.IgnoreCase);

        sealed class Media
        {
            public ZipArchiveEntry Voce, Json;
            public string Cartella, Nome, Tipo;
            public bool NomeOriginale; // il JSON è proprio il suo, quindi vale anche il titolo
        }

        readonly List<string> zip;
        readonly bool[] daTenere;
        readonly List<Media> media = new List<Media>();
        readonly Dictionary<string, ZipArchiveEntry> json = new Dictionary<string, ZipArchiveEntry>(StringComparer.OrdinalIgnoreCase);
        volatile bool annullato;
        bool altriServizi, sconosciuti, partiMancanti;
        int senzaData;

        public readonly List<string> Errori = new List<string>();
        public volatile int Totale, Video, Fatti, Salvati, Falliti;
        public volatile string FileCorrente = "";
        public volatile bool DiscoPieno;
        /// <summary>Spazio occupato da foto e video una volta estratti.</summary>
        public long Byte;
        /// <summary>Che cosa succederà agli zip, da dire prima di importare.</summary>
        public string Avvertenza { get; private set; }

        public Takeout(List<string> file)
        {
            zip = file;
            daTenere = new bool[file.Count];
        }

        static string T(string testo) { return Testi.T(testo); }

        static HashSet<string> Tipi(string elenco) { return new HashSet<string>(elenco.Split(' ').Select(t => "." + t), StringComparer.OrdinalIgnoreCase); }

        // ------------------------------------------------------------ ricerca

        /// <summary>Esportazioni finite di scaricare nella cartella Download.</summary>
        public static List<string> Cerca()
        {
            try
            {
                // un download in corso ha un altro nome o, con Firefox, un segnaposto vuoto
                return new DirectoryInfo(CartellaDownload()).GetFiles("takeout-*.zip").Where(f => f.Length > 0)
                    .Select(f => f.FullName).OrderBy(f => f, StringComparer.OrdinalIgnoreCase).ToList();
            }
            catch (Exception) { return new List<string>(); } // cartella non disponibile: resta "Scegli i file"
        }

        /// <summary>Le parti arrivano una alla volta: prima di importare da soli si aspetta che non ne arrivino più.</summary>
        public static bool Ferme(IEnumerable<string> file)
        {
            double attesa = 600;
#if PROVA
            attesa = double.Parse(Environment.GetEnvironmentVariable("FINTO_ATTESA") ?? "600");
#endif
            try
            {
                var cartella = new DirectoryInfo(CartellaDownload());
                return !cartella.EnumerateFiles().Any(f => f.Extension == ".crdownload" || f.Extension == ".part" || f.Extension == ".partial") &&
                    file.All(f => (DateTime.UtcNow - File.GetLastWriteTimeUtc(f)).TotalSeconds > attesa);
            }
            catch (IOException) { return false; }
            catch (UnauthorizedAccessException) { return false; }
        }

        public static string CartellaDownload()
        {
#if PROVA
            string finta = Environment.GetEnvironmentVariable("FINTO_DOWNLOAD");
            if (finta != null) return finta;
#endif
            string p;
            Marshal.ThrowExceptionForHR(SHGetKnownFolderPath(new Guid("374DE290-123F-4565-9164-39C4925E467B"), 0, IntPtr.Zero, out p));
            return p;
        }

        // ------------------------------------------------------------ lettura

        List<ZipArchive> Apri()
        {
            var archivi = new List<ZipArchive>();
            try
            {
                var voci = new List<KeyValuePair<int, ZipArchiveEntry>>();
                for (int i = 0; i < zip.Count; i++)
                {
                    string nome = Path.GetFileName(zip[i]);
                    try
                    {
                        var a = ZipFile.OpenRead(zip[i]);
                        archivi.Add(a);
                        foreach (var v in a.Entries) voci.Add(new KeyValuePair<int, ZipArchiveEntry>(i, v));
                    }
                    catch (InvalidDataException) { throw new InvalidDataException(T("Il file ") + nome + T(" è incompleto o danneggiato. Scaricalo di nuovo.")); }
                    catch (FileNotFoundException) { throw new FileNotFoundException(T("Non trovo più il file ") + nome + "."); }
                    catch (IOException) { throw new IOException(T("Non riesco ad aprire il file ") + nome + T(". Controlla che il download sia finito.")); }
                }
                var foto = new HashSet<string>(voci.Select(v => v.Value.FullName.Split('/', '\\')).Where(p => p.Length > 3 && RxJsonFoto.IsMatch(p[p.Length - 1])).Select(p => p[1]));
                foreach (var v in voci) Classifica(v.Value, v.Key, foto);
                foreach (var m in media) TrovaJson(m);
                Byte = media.Sum(m => Math.Max(0, m.Voce.Length));
                Totale = media.Count;
                Video = media.Count(m => TipiVideo.Contains(m.Tipo));
                CercaPartiMancanti();
                return archivi;
            }
            catch (Exception) { foreach (var a in archivi) a.Dispose(); throw; }
        }

        void Classifica(ZipArchiveEntry v, int i, HashSet<string> cartelleFoto)
        {
            var parti = v.FullName.Split('/', '\\');
            string nome = parti[parti.Length - 1];
            if (nome.Length == 0) return; // cartella
            string tipo = Path.GetExtension(Pulisci(nome));
            if (parti.Length < 3) // indice dell'esportazione, accanto alle cartelle dei servizi
            {
                if (!TipiAccessori.Contains(tipo)) altriServizi = daTenere[i] = true;
                return;
            }
            if (!cartelleFoto.Contains(parti[1]) && !RxCartellaFoto.IsMatch(parti[1])) { altriServizi = daTenere[i] = true; return; }
            string cartella = string.Join("/", parti, 0, parti.Length - 1);
            if (TipiFoto.Contains(tipo) || TipiVideo.Contains(tipo)) media.Add(new Media { Voce = v, Cartella = cartella, Nome = nome, Tipo = tipo });
            else if (!TipiAccessori.Contains(tipo)) { sconosciuti = daTenere[i] = true; Errori.Add(T("Tipo di file non riconosciuto: ") + v.FullName); }
            else if (!json.ContainsKey(cartella + "/" + nome)) json.Add(cartella + "/" + nome, v);
        }

        void CercaPartiMancanti()
        {
            var mancanti = new List<string>();
            foreach (var g in zip.Select(z => RxParte.Match(Path.GetFileName(z))).Where(m => m.Success).GroupBy(m => m.Groups[1].Value, StringComparer.OrdinalIgnoreCase))
            {
                var numeri = new HashSet<int>(g.Select(m => int.Parse(m.Groups[2].Value)));
                mancanti.AddRange(Enumerable.Range(1, numeri.Max()).Where(n => !numeri.Contains(n)).Select(n => n.ToString("000")));
            }
            partiMancanti = mancanti.Count > 0;
            var motivi = new List<string>();
            if (partiMancanti) motivi.Add(T("Mancano delle parti dell'esportazione (") + string.Join(", ", mancanti.Take(5)) + T("). Scaricale e scegli di nuovo i file, oppure continua: gli zip saranno conservati."));
            else motivi.Add(T("Alla fine restano solo foto e video: i file zip importati vanno nel Cestino."));
            if (altriServizi) motivi.Add(T("Restano quelli che contengono anche dati di altri servizi Google."));
            if (sconosciuti) motivi.Add(T("Restano quelli con file che non riconosco come foto o video."));
            Avvertenza = string.Join(" ", motivi);
        }

        // ------------------------------------------------------------ JSON

        void TrovaJson(Media m)
        {
            m.Json = Json(m.Cartella, m.Nome);
            m.NomeOriginale = m.Json != null;
            if (m.Json != null) return;
            // la copia modificata non ha un JSON suo: usa quello dell'originale
            var x = RxModificata.Match(m.Nome);
            if (x.Success) m.Json = Json(m.Cartella, x.Groups[1].Value + x.Groups[2].Value + x.Groups[3].Value);
            // il video di una Live Photo usa quello della foto
            if (m.Json != null || !TipiVideo.Contains(m.Tipo)) return;
            string base_ = Path.GetFileNameWithoutExtension(Pulisci(m.Nome));
            m.Json = new[] { ".HEIC", ".JPG", ".JPEG", ".HEIF", ".PNG" }.Select(t => Json(m.Cartella, base_ + t)).FirstOrDefault(j => j != null);
        }

        ZipArchiveEntry Json(string cartella, string nome)
        {
            foreach (var n in NomiJson(nome))
            {
                ZipArchiveEntry v;
                if (json.TryGetValue(cartella + "/" + n + ".json", out v)) return v;
            }
            return null;
        }

        /// <summary>
        /// Nomi possibili del JSON di una foto, senza ".json". Google tronca il nome a 46 caratteri e
        /// sposta il numero dei doppioni: IMG(1).jpg ha IMG.jpg.supplemental-metadata(1).json.
        /// </summary>
        static IEnumerable<string> NomiJson(string nome)
        {
            var m = RxNumerato.Match(nome);
            if (m.Success) foreach (var t in Tronchi(m.Groups[1].Value + m.Groups[3].Value, 46 - m.Groups[2].Length)) yield return t + m.Groups[2].Value;
            foreach (var t in Tronchi(nome, 46)) yield return t;
        }

        static IEnumerable<string> Tronchi(string nome, int minimo)
        {
            string pieno = nome + ".supplemental-metadata";
            for (int l = pieno.Length; l >= Math.Min(nome.Length, minimo); l--) yield return pieno.Substring(0, l);
        }

        sealed class Dati
        {
            public DateTime? Scatto; // UTC
            public string Titolo, Descrizione;
            public double? Latitudine, Longitudine, Altitudine;
        }

        static Dati LeggiJson(Media m)
        {
            var r = new Dati();
            if (m.Json == null || m.Json.Length > 1 << 20) return r; // quelli di Google sono di pochi KB
            try
            {
                Dictionary<string, object> d;
                var testo = new char[m.Json.Length]; // non oltre quanto dichiara lo zip
                using (var s = new StreamReader(m.Json.Open(), Encoding.UTF8)) d = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(new string(testo, 0, s.ReadBlock(testo, 0, testo.Length)));
                object o;
                if (d.TryGetValue("title", out o)) r.Titolo = o as string;
                if (d.TryGetValue("description", out o)) r.Descrizione = o as string;
                if (d.TryGetValue("geoData", out o) && o is Dictionary<string, object>)
                {
                    var g = (Dictionary<string, object>)o;
                    double lat = Convert.ToDouble(g["latitude"], CultureInfo.InvariantCulture), lon = Convert.ToDouble(g["longitude"], CultureInfo.InvariantCulture);
                    // zero e zero vuol dire "posizione sconosciuta"
                    if ((lat != 0 || lon != 0) && Math.Abs(lat) <= 90 && Math.Abs(lon) <= 180) { r.Latitudine = lat; r.Longitudine = lon; }
                    if (g.TryGetValue("altitude", out o)) r.Altitudine = Convert.ToDouble(o, CultureInfo.InvariantCulture);
                }
                if (!d.TryGetValue("photoTakenTime", out o)) return r;
                long secondi = long.Parse((string)((Dictionary<string, object>)o)["timestamp"], CultureInfo.InvariantCulture);
                var data = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddSeconds(secondi);
                if (data.Year >= 1800) r.Scatto = data;
            }
            catch (Exception) { } // JSON rovinato: vale quello che si è letto fin lì
            return r;
        }

        // ------------------------------------------------------------ importazione

        public void Conta()
        {
            foreach (var a in Apri()) a.Dispose();
        }

        public void Annulla() { annullato = true; }

        public void Importa(string destinazione, bool completa)
        {
            var archivi = Apri();
            importati = new Importati();
            try
            {
                try { foreach (var f in Directory.GetFiles(destinazione, "*" + Parziale + "*", SearchOption.AllDirectories)) File.Delete(f); } // resti di un'interruzione
                catch (UnauthorizedAccessException) { }
                // prima le foto con la data: le copie senza JSON (album) si riconoscono da quelle già salvate
                foreach (var m in media.OrderBy(x => x.Json == null))
                {
                    if (annullato) return;
                    try { Salva(m, destinazione, completa); }
                    catch (OperationCanceledException) { return; }
                    catch (Exception ex)
                    {
                        Errori.Add(m.Voce.FullName + ": " + ex.Message);
                        int codice = ex.HResult & 0xFFFF;
                        if (ex is IOException && (codice == 112 || codice == 39)) { DiscoPieno = true; return; }
                        Falliti++;
                    }
                    Fatti++;
                }
            }
            finally { importati.Scrivi(); foreach (var a in archivi) a.Dispose(); }
        }
        Importati importati;

        void Salva(Media m, string destinazione, bool completa)
        {
            var dati = LeggiJson(m);
            string nome = Pulisci(m.Nome);
            if (m.NomeOriginale && dati.Titolo != null && string.Equals(Path.GetExtension(Pulisci(dati.Titolo)), Path.GetExtension(nome), StringComparison.OrdinalIgnoreCase)) nome = Pulisci(dati.Titolo);
            FileCorrente = nome;

            uint crc = Crc(m.Voce);
            string chiave = crc.ToString("x8") + "|" + m.Voce.Length + "|" + m.Nome;
            // senza JSON basta che la stessa foto sia già nella destinazione, in qualunque mese
            if (importati.Contiene(chiave, dati.Scatto == null ? null : Cartella(m, destinazione, dati.Scatto), destinazione)) return;

            string parziale = Path.Combine(destinazione, Guid.NewGuid().ToString("N") + Parziale);
            try
            {
                Estrai(m.Voce, parziale, crc);
                DateTime? data = dati.Scatto ?? Metadati.Data(parziale, m.Tipo);
                if (completa && Metadati.Jpeg(nome)) Metadati.Completa(parziale, data, dati.Latitudine, dati.Longitudine, dati.Altitudine, dati.Descrizione);
                if (data != null)
                {
                    try { File.SetCreationTimeUtc(parziale, data.Value); File.SetLastWriteTimeUtc(parziale, data.Value); }
                    catch (ArgumentOutOfRangeException) { } // data che il disco non sa rappresentare
                }
                string cartella = Cartella(m, destinazione, data);
                Directory.CreateDirectory(cartella);
                string file;
                for (int n = 1; ; n++)
                {
                    file = Path.Combine(cartella, n == 1 ? nome : Path.GetFileNameWithoutExtension(nome) + " (" + n + ")" + Path.GetExtension(nome));
                    if (!File.Exists(file)) { File.Move(parziale, file); Salvati++; if (data == null) senzaData++; break; }
                    if (Uguali(parziale, file)) break; // già importata, o copia dentro un album
                }
                importati.Aggiungi(chiave, file);
            }
            finally { File.Delete(parziale); }
        }

        static string Cartella(Media m, string destinazione, DateTime? data)
        {
            if (data != null)
            {
                var locale = data.Value.ToLocalTime();
                return Path.Combine(destinazione, locale.ToString("yyyy", CultureInfo.InvariantCulture), locale.ToString("MM", CultureInfo.InvariantCulture));
            }
            var anno = RxAnno.Match(m.Cartella.Substring(m.Cartella.LastIndexOf('/') + 1));
            return anno.Success ? Path.Combine(destinazione, anno.Groups[1].Value, T("Senza mese")) : Path.Combine(destinazione, T("Senza data"));
        }

        // .NET Framework legge l'impronta dallo zip ma non la controlla e non la mostra
        static readonly FieldInfo CampoCrc = typeof(ZipArchiveEntry).GetField("_crc32", BindingFlags.Instance | BindingFlags.NonPublic);

        static uint Crc(ZipArchiveEntry v)
        {
            if (CampoCrc == null) throw new NotSupportedException("CRC");
            return (uint)CampoCrc.GetValue(v);
        }

        void Estrai(ZipArchiveEntry v, string file, uint atteso)
        {
            uint crc = 0;
            using (var da = v.Open())
            using (var a = new FileStream(file, FileMode.Create, FileAccess.Write, FileShare.None))
            {
                var b = new byte[1 << 17];
                int n;
                while ((n = da.Read(b, 0, b.Length)) > 0)
                {
                    if (annullato) throw new OperationCanceledException();
                    // il conto dello spazio si fida della dimensione dichiarata: non si scrive un byte di più
                    if (a.Position + n > v.Length) throw new InvalidDataException(T("il file nello zip è più grande di quanto dichiara"));
                    crc = RtlComputeCrc32(crc, b, n);
                    a.Write(b, 0, n);
                }
                if (a.Length != v.Length || crc != atteso) throw new InvalidDataException(T("il file nello zip è danneggiato"));
            }
        }
        [DllImport("ntdll.dll")] static extern uint RtlComputeCrc32(uint parziale, byte[] dati, int lungo);

        /// <summary>Due JPEG sono uguali se lo è l'immagine: i dati aggiunti da questo programma non contano.</summary>
        bool Uguali(string uno, string due)
        {
            using (var x = new BufferedStream(File.OpenRead(uno), 1 << 17))
            using (var y = new BufferedStream(File.OpenRead(due), 1 << 17))
            {
                long i = -1, j = -1;
                if (Metadati.Jpeg(due)) { i = Metadati.InizioImmagine(x); j = Metadati.InizioImmagine(y); }
                if (i < 0 || j < 0) i = j = 0;
                if (x.Length - i != y.Length - j) return false;
                x.Position = i;
                y.Position = j;
                int a, n = 0;
                do
                {
                    if ((++n & 0xFFFFF) == 0 && annullato) throw new OperationCanceledException();
                    a = x.ReadByte();
                    if (a != y.ReadByte()) return false;
                } while (a >= 0);
                return true;
            }
        }

        /// <summary>
        /// Foto già importate, riconosciute dall'impronta nello zip: una seconda importazione non deve rileggerle.
        /// Vale solo se il file è ancora al suo posto e non è cambiato.
        /// </summary>
        sealed class Importati
        {
            static readonly string Percorso = Path.Combine(AreaTemporanea.Dati, "importati.txt");
            static readonly object blocco = new object(); // più account possono importare insieme

            readonly Dictionary<string, List<string[]>> note = new Dictionary<string, List<string[]>>();
            readonly List<string> nuove = new List<string>();

            public Importati()
            {
                lock (blocco)
                    if (File.Exists(Percorso))
                        foreach (var riga in File.ReadLines(Percorso)) Ricorda(riga.Split('\t'));
            }

            void Ricorda(string[] r)
            {
                if (r.Length != 4) return;
                List<string[]> l;
                if (!note.TryGetValue(r[0], out l)) note.Add(r[0], l = new List<string[]>());
                l.Add(r);
            }

            public bool Contiene(string chiave, string cartella, string destinazione)
            {
                List<string[]> l;
                if (!note.TryGetValue(chiave, out l)) return false;
                return l.Any(r => (cartella != null ? string.Equals(Path.GetDirectoryName(r[1]), cartella, StringComparison.OrdinalIgnoreCase)
                        : r[1].StartsWith(destinazione.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase)) && Firma(r[1]) == r[2] + "\t" + r[3]);
            }

            static string Firma(string file)
            {
                var f = new FileInfo(file);
                return f.Exists ? f.Length + "\t" + f.LastWriteTimeUtc.Ticks : null;
            }

            public void Aggiungi(string chiave, string file)
            {
                string riga = chiave + "\t" + file + "\t" + Firma(file);
                Ricorda(riga.Split('\t'));
                nuove.Add(riga);
                if (nuove.Count >= 200) Scrivi();
            }

            public void Scrivi()
            {
                lock (blocco)
                {
                    try
                    {
                        Directory.CreateDirectory(AreaTemporanea.Dati);
                        File.AppendAllLines(Percorso, nuove);
                    }
                    catch (IOException) { } // serve solo a fare prima
                    catch (UnauthorizedAccessException) { }
                    nuove.Clear();
                }
            }
        }

        /// <summary>I nomi arrivano da fuori: niente percorsi, caratteri vietati o nomi riservati di Windows.</summary>
        static string Pulisci(string nome)
        {
            var vietati = Path.GetInvalidFileNameChars();
            string p = new string(nome.Select(c => vietati.Contains(c) ? '_' : c).ToArray()).TrimEnd('.', ' ');
            if (p.Length == 0 || RxRiservato.IsMatch(p)) p = "_" + p;
            string tipo = Path.GetExtension(p);
            return p.Length <= 180 || tipo.Length > 20 ? p.Substring(0, Math.Min(p.Length, 180)) : p.Substring(0, 180 - tipo.Length) + tipo;
        }

        // ------------------------------------------------------------ zip importati

        /// <summary>Sposta nel Cestino gli zip importati senza errori e restituisce la nota da mostrare.</summary>
        public string Cestina()
        {
            int tolti = 0;
            for (int i = 0; i < zip.Count; i++)
            {
                if (daTenere[i] || partiMancanti) continue;
                // 3 = FO_DELETE; ALLOWUNDO | NOCONFIRMATION | SILENT | WANTNUKEWARNING: se nel Cestino non c'entra, Windows chiede prima
                var op = new SHFILEOPSTRUCT { wFunc = 3, pFrom = zip[i] + "\0", fFlags = 0x40 | 0x10 | 0x4 | 0x4000 };
                SHFileOperation(ref op);
                if (!File.Exists(zip[i])) tolti++;
            }
            string nota = tolti == zip.Count ? T("I file zip sono nel Cestino: svuotalo per liberare spazio.")
                : (tolti > 0 ? T("File zip nel Cestino: ") + tolti + ". " : "") + T("File zip conservati: ") + (zip.Count - tolti) + "." +
                    (partiMancanti ? T(" Mancano delle parti dell'esportazione.") : altriServizi ? T(" Contengono anche dati di altri servizi Google.") : sconosciuti ? T(" Contengono file che non riconosco come foto o video.") : "");
            if (senzaData > 0) nota += T(" Foto e video senza la data di Google: ") + Account.N(senzaData) + T(", in \"Senza mese\" o \"Senza data\".");
            return nota;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        struct SHFILEOPSTRUCT
        {
            public IntPtr hwnd;
            public uint wFunc;
            public string pFrom, pTo;
            public ushort fFlags;
            public bool fAnyOperationsAborted;
            public IntPtr hNameMappings;
            public string lpszProgressTitle;
        }
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SHFileOperation(ref SHFILEOPSTRUCT op);
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SHGetKnownFolderPath([MarshalAs(UnmanagedType.LPStruct)] Guid id, uint flags, IntPtr token, out string p);
    }
}
