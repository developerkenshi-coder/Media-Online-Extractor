using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Linq;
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

        // la cartella ha il nome nella lingua dell'account: Google Foto, Google Photos, Google Fotos, Zdjęcia Google...
        // shortcut: riconosce solo le lingue con "foto/photo/zdj", ampliare se un'esportazione risulta senza foto
        static readonly Regex RxCartellaFoto = new Regex("photo|foto|фото|zdj", RegexOptions.IgnoreCase);
        static readonly Regex RxAnno = new Regex(@"\b((?:18|19|20)\d\d)$");
        static readonly Regex RxNumerato = new Regex(@"^(.+)(\(\d+\))(\.[^.]*)?$");
        static readonly Regex RxModificata = new Regex(@"^(.+)-(?:edited|modificat[oa]|bearbeitet|modifié|editad[oa])(\(\d+\))?(\.[^.]+)$", RegexOptions.IgnoreCase);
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
        readonly Dictionary<string, List<string>> salvati = new Dictionary<string, List<string>>(StringComparer.OrdinalIgnoreCase);
        volatile bool annullato;
        bool altriServizi, sconosciuti, partiMancanti;
        int senzaData;

        public readonly List<string> Errori = new List<string>();
        public volatile int Totale, Video, Fatti, Salvati, Falliti;
        public volatile string FileCorrente = "";
        public volatile bool DiscoPieno;
        /// <summary>Che cosa succederà agli zip, da dire prima di importare.</summary>
        public string Avvertenza { get; private set; }

        public Takeout(List<string> file)
        {
            zip = file;
            daTenere = new bool[file.Count];
        }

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
                for (int i = 0; i < zip.Count; i++)
                {
                    string nome = Path.GetFileName(zip[i]);
                    try
                    {
                        var a = ZipFile.OpenRead(zip[i]);
                        archivi.Add(a);
                        foreach (var v in a.Entries) Classifica(v, i);
                    }
                    catch (InvalidDataException) { throw new InvalidDataException("Il file " + nome + " è incompleto o danneggiato. Scaricalo di nuovo."); }
                    catch (FileNotFoundException) { throw new FileNotFoundException("Non trovo più il file " + nome + "."); }
                    catch (IOException) { throw new IOException("Non riesco ad aprire il file " + nome + ". Controlla che il download sia finito."); }
                }
                foreach (var m in media) TrovaJson(m);
                Totale = media.Count;
                Video = media.Count(m => TipiVideo.Contains(m.Tipo));
                CercaPartiMancanti();
                return archivi;
            }
            catch (Exception) { foreach (var a in archivi) a.Dispose(); throw; }
        }

        void Classifica(ZipArchiveEntry v, int i)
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
            if (!RxCartellaFoto.IsMatch(parti[1])) { altriServizi = daTenere[i] = true; return; }
            string cartella = string.Join("/", parti, 0, parti.Length - 1);
            if (TipiFoto.Contains(tipo) || TipiVideo.Contains(tipo)) media.Add(new Media { Voce = v, Cartella = cartella, Nome = nome, Tipo = tipo });
            else if (!TipiAccessori.Contains(tipo)) { sconosciuti = daTenere[i] = true; Errori.Add("Tipo di file non riconosciuto: " + v.FullName); }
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
            if (partiMancanti) motivi.Add("Mancano delle parti dell'esportazione (" + string.Join(", ", mancanti.Take(5)) + "). Scaricale e scegli di nuovo i file, oppure continua: gli zip saranno conservati.");
            else motivi.Add("Alla fine restano solo foto e video: i file zip importati vanno nel Cestino.");
            if (altriServizi) motivi.Add("Restano quelli che contengono anche dati di altri servizi Google.");
            if (sconosciuti) motivi.Add("Restano quelli con file che non riconosco come foto o video.");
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

        /// <summary>Data dello scatto (UTC) e nome originale. La data è null se il JSON manca o non la contiene.</summary>
        static DateTime? LeggiJson(Media m, out string titolo)
        {
            titolo = null;
            if (m.Json == null) return null;
            try
            {
                Dictionary<string, object> d;
                using (var r = new StreamReader(m.Json.Open(), Encoding.UTF8)) d = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(r.ReadToEnd());
                object o;
                if (d.TryGetValue("title", out o)) titolo = o as string;
                if (!d.TryGetValue("photoTakenTime", out o)) return null;
                long secondi = long.Parse((string)((Dictionary<string, object>)o)["timestamp"], CultureInfo.InvariantCulture);
                var data = new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddSeconds(secondi);
                return data.Year < 1800 ? (DateTime?)null : data;
            }
            catch (Exception) { return null; } // JSON rovinato: la foto si salva lo stesso, senza data
        }

        // ------------------------------------------------------------ importazione

        public void Conta()
        {
            foreach (var a in Apri()) a.Dispose();
        }

        public void Annulla() { annullato = true; }

        public void Importa(string destinazione)
        {
            var archivi = Apri();
            try
            {
                try { foreach (var f in Directory.GetFiles(destinazione, "*" + Parziale, SearchOption.AllDirectories)) File.Delete(f); } // resti di un'interruzione
                catch (UnauthorizedAccessException) { }
                // prima le foto con la data: le copie senza JSON (album) si riconoscono da quelle già salvate
                foreach (var m in media.OrderBy(x => x.Json == null))
                {
                    if (annullato) return;
                    try { Salva(m, destinazione); }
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
            finally { foreach (var a in archivi) a.Dispose(); }
        }

        void Salva(Media m, string destinazione)
        {
            string titolo;
            DateTime? data = LeggiJson(m, out titolo);
            string nome = Pulisci(m.Nome);
            if (m.NomeOriginale && titolo != null && string.Equals(Path.GetExtension(Pulisci(titolo)), Path.GetExtension(nome), StringComparison.OrdinalIgnoreCase)) nome = Pulisci(titolo);
            FileCorrente = nome;

            string cartella;
            if (data != null)
            {
                var locale = data.Value.ToLocalTime();
                cartella = Path.Combine(destinazione, locale.ToString("yyyy", CultureInfo.InvariantCulture), locale.ToString("MM", CultureInfo.InvariantCulture));
            }
            else
            {
                string chiave = m.Nome + "|" + m.Voce.Length;
                if (salvati.ContainsKey(chiave) && salvati[chiave].Any(f => Uguali(m.Voce, f))) return;
                var anno = RxAnno.Match(m.Cartella);
                cartella = anno.Success ? Path.Combine(destinazione, anno.Groups[1].Value, "Senza mese") : Path.Combine(destinazione, "Senza data");
                senzaData++;
            }
            Directory.CreateDirectory(cartella);

            string file;
            for (int n = 1; ; n++)
            {
                file = Path.Combine(cartella, n == 1 ? nome : Path.GetFileNameWithoutExtension(nome) + " (" + n + ")" + Path.GetExtension(nome));
                if (!File.Exists(file)) { Estrai(m.Voce, file, data); Salvati++; break; }
                if (Uguali(m.Voce, file)) break; // già importata, o copia dentro un album
            }
            string k = m.Nome + "|" + m.Voce.Length;
            if (!salvati.ContainsKey(k)) salvati.Add(k, new List<string>());
            salvati[k].Add(file);
        }

        void Estrai(ZipArchiveEntry v, string file, DateTime? data)
        {
            string parziale = file + Parziale;
            try
            {
                using (var da = v.Open())
                using (var a = new FileStream(parziale, FileMode.Create, FileAccess.Write, FileShare.None))
                {
                    var b = new byte[1 << 17];
                    int n;
                    while ((n = da.Read(b, 0, b.Length)) > 0)
                    {
                        if (annullato) throw new OperationCanceledException();
                        a.Write(b, 0, n);
                    }
                    if (a.Length != v.Length) throw new InvalidDataException("il file nello zip è incompleto");
                }
                if (data != null)
                {
                    try { File.SetCreationTimeUtc(parziale, data.Value); File.SetLastWriteTimeUtc(parziale, data.Value); }
                    catch (ArgumentOutOfRangeException) { } // data che il disco non sa rappresentare
                }
                File.Move(parziale, file);
            }
            catch (Exception) { File.Delete(parziale); throw; }
        }

        bool Uguali(ZipArchiveEntry v, string file)
        {
            var info = new FileInfo(file);
            if (!info.Exists || info.Length != v.Length) return false;
            using (var x = new BufferedStream(v.Open(), 1 << 17))
            using (var y = new BufferedStream(info.OpenRead(), 1 << 17))
            {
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
            string nota = tolti == zip.Count ? "I file zip sono nel Cestino: svuotalo per liberare spazio."
                : (tolti > 0 ? "File zip nel Cestino: " + tolti + ". " : "") + "File zip conservati: " + (zip.Count - tolti) + "." +
                    (partiMancanti ? " Mancano delle parti dell'esportazione." : altriServizi ? " Contengono anche dati di altri servizi Google." : sconosciuti ? " Contengono file che non riconosco come foto o video." : "");
            if (senzaData > 0) nota += " Foto e video senza la data di Google: " + Account.N(senzaData) + ", in \"Senza mese\" o \"Senza data\".";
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
