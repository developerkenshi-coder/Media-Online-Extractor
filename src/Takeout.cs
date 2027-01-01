using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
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
    public sealed class Takeout : Importatore
    {
        static readonly HashSet<string> TipiAccessori = Tipi("json html");

        // la cartella delle foto ha il nome nella lingua dell'account: si riconosce dai JSON accanto alle foto, in ogni lingua
        static readonly Regex RxJsonFoto = new Regex(@"\.(jpe?g|heic|heif|png|gif|webp|mp4|mov|dng)(\.[a-z-]*)?(\(\d+\))?\.json$", RegexOptions.IgnoreCase);
        // senza nemmeno un JSON resta il nome, nelle lingue più comuni
        static readonly Regex RxCartellaFoto = new Regex("photo|foto|фото|zdj|写真|照片|相片|フォト|포토|사진", RegexOptions.IgnoreCase);
        static readonly Regex RxAnno = new Regex(@"(?<!\d)((?:18|19|20)\d\d)(?!\d)");
        static readonly Regex RxNumerato = new Regex(@"^(.+)(\(\d+\))(\.[^.]*)?$");
        static readonly Regex RxModificata = new Regex(@"^(.+)-[^-]+?(\(\d+\))?(\.[^.]+)$"); // IMG-modificato.jpg, in ogni lingua
        static readonly Regex RxParte = new Regex(@"^(takeout-.+)-(\d{3})(?: ?\(\d+\))?\.zip$", RegexOptions.IgnoreCase);

        sealed class Media
        {
            public VoceZip Voce, Json;
            public string Cartella, Nome, Tipo;
            public string Aggiunta = ""; // estensione vera di un file che Google lascia senza
            public bool NomeOriginale; // il JSON è proprio il suo, quindi vale anche il titolo
        }

        readonly List<string> zip;
        readonly bool[] daTenere;
        readonly List<Media> media = new List<Media>();
        readonly Dictionary<string, VoceZip> json = new Dictionary<string, VoceZip>(StringComparer.OrdinalIgnoreCase);
        bool altriServizi, sconosciuti, partiMancanti;

        public Takeout(List<string> file)
        {
            zip = file;
            daTenere = new bool[file.Count];
        }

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

        List<ArchivioZip> Apri()
        {
            var archivi = new List<ArchivioZip>();
            try
            {
                var voci = new List<KeyValuePair<int, VoceZip>>();
                for (int i = 0; i < zip.Count; i++)
                {
                    string nome = Path.GetFileName(zip[i]);
                    try
                    {
                        var a = new ArchivioZip(zip[i]);
                        archivi.Add(a);
                        foreach (var v in a.Voci) voci.Add(new KeyValuePair<int, VoceZip>(i, v));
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

        void Classifica(VoceZip v, int i, HashSet<string> cartelleFoto)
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
            string vero = TipiAccessori.Contains(tipo) || (TipiFoto.Contains(tipo) || TipiVideo.Contains(tipo)) && !tipo.Equals(".mp", StringComparison.OrdinalIgnoreCase) ? null : Riconosci(v);
            if (vero != null) media.Add(new Media { Voce = v, Cartella = cartella, Nome = nome, Tipo = vero, Aggiunta = vero });
            else if (TipiFoto.Contains(tipo) || TipiVideo.Contains(tipo)) media.Add(new Media { Voce = v, Cartella = cartella, Nome = nome, Tipo = tipo });
            else if (!TipiAccessori.Contains(tipo)) { sconosciuti = daTenere[i] = true; Errori.Add(T("Tipo di file non riconosciuto: ") + v.FullName); }
            else if (!json.ContainsKey(cartella + "/" + nome)) json.Add(cartella + "/" + nome, v);
        }

        /// <summary>I video delle foto in movimento arrivano come .MP, .MP.COVER o senza estensione: si guarda il contenuto.</summary>
        static string Riconosci(VoceZip v)
        {
            var b = new byte[12];
            try
            {
                using (var s = v.Open())
                    for (int n, fatti = 0; fatti < b.Length && (n = s.Read(b, fatti, b.Length - fatti)) > 0; ) fatti += n;
            }
            catch (InvalidDataException) { return null; }
            if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return ".jpg";
            string blocco = Encoding.ASCII.GetString(b, 4, 4);
            if (blocco == "wide" || blocco == "mdat" || blocco == "moov") return ".mov"; // QuickTime può non avere ftyp
            if (blocco != "ftyp") return null;
            string marca = Encoding.ASCII.GetString(b, 8, 4);
            return marca == "qt  " ? ".mov" : marca.StartsWith("hei") || marca == "mif1" ? ".heic" : ".mp4";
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
            // il video di una Live Photo o di una foto in movimento usa quello della foto
            if (m.Json != null || !TipiVideo.Contains(m.Tipo)) return;
            string base_ = Path.GetFileNameWithoutExtension(Pulisci(m.Nome));
            m.Json = new[] { ".HEIC", ".JPG", ".JPEG", ".HEIF", ".PNG" }.SelectMany(t => new[] { m.Nome + t, base_ + t }).Select(n => Json(m.Cartella, n)).FirstOrDefault(j => j != null);
        }

        VoceZip Json(string cartella, string nome)
        {
            foreach (var n in NomiJson(nome))
            {
                VoceZip v;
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

        public override void Conta()
        {
            foreach (var a in Apri()) a.Dispose();
        }

        public override void Importa(string destinazione, bool completa)
        {
            var archivi = Apri();
            // prima le foto con la data: le copie senza JSON (album) si riconoscono da quelle già salvate
            try { Importa(media.OrderBy(x => x.Json == null), m => m.Voce.FullName, destinazione, m => Salva(m, destinazione, completa)); }
            finally { foreach (var a in archivi) a.Dispose(); }
        }

        void Salva(Media m, string destinazione, bool completa)
        {
            var dati = LeggiJson(m);
            string nome = Pulisci(m.Nome);
            if (m.NomeOriginale && dati.Titolo != null && string.Equals(Path.GetExtension(Pulisci(dati.Titolo)), Path.GetExtension(nome), StringComparison.OrdinalIgnoreCase)) nome = Pulisci(dati.Titolo);
            nome += m.Aggiunta;
            FileCorrente = nome;

            string chiave = m.Voce.Crc.ToString("x8") + "|" + m.Voce.Length + "|" + m.Nome;
            // senza JSON basta che la stessa foto sia già nella destinazione, in qualunque mese
            if (GiaImportata(chiave, dati.Scatto == null ? null : Cartella(m, destinazione, dati.Scatto), destinazione)) return;

            string parziale = NuovoParziale(destinazione);
            try
            {
                DateTime? data = dati.Scatto;
                // shortcut: un JPEG oltre 256 MB resta senza i dati aggiunti; se servirà, completarlo su disco
                if (completa && Metadati.Jpeg(nome) && m.Voce.Length <= 1 << 28)
                {
                    // in memoria: completato su disco, verrebbe scritto due volte
                    var foto = new MemoryStream((int)m.Voce.Length);
                    Estrai(m.Voce, foto);
                    data = data ?? Metadati.Data(foto, m.Tipo);
                    foto = Metadati.Completa(foto, data, dati.Latitudine, dati.Longitudine, dati.Altitudine, dati.Descrizione);
                    using (var a = Crea(parziale, foto.Length)) foto.WriteTo(a);
                }
                else
                {
                    using (var a = Crea(parziale, m.Voce.Length)) Estrai(m.Voce, a);
                    data = data ?? Metadati.Data(parziale, m.Tipo);
                }
                string vecchia = dati.Scatto == null ? null : SenzaMese(chiave, destinazione);
                Deposita(parziale, nome, data, Cartella(m, destinazione, data), chiave);
                if (vecchia != null) File.Delete(vecchia); // importata prima che arrivasse la parte con la sua data: ora è al posto giusto
            }
            finally { File.Delete(parziale); }
        }

        static string Cartella(Media m, string destinazione, DateTime? data)
        {
            if (data != null) return CartellaMese(destinazione, data.Value);
            var anno = RxAnno.Match(m.Cartella.Substring(m.Cartella.LastIndexOf('/') + 1));
            return anno.Success ? Path.Combine(destinazione, anno.Groups[1].Value, T("Senza mese")) : Path.Combine(destinazione, T("Senza data"));
        }

        /// <summary>Lo spazio si prenota subito: il file resta in un pezzo solo e il disco pieno si scopre prima.</summary>
        static FileStream Crea(string file, long lungo)
        {
            var a = new FileStream(file, FileMode.Create, FileAccess.Write, FileShare.None);
            try { a.SetLength(lungo); return a; }
            catch (Exception) { a.Dispose(); throw; }
        }

        void Estrai(VoceZip v, Stream a)
        {
            uint crc = 0;
            using (var da = v.Open())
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
                if (a.Position != v.Length || crc != v.Crc) throw new InvalidDataException(T("il file nello zip è danneggiato"));
            }
        }
        [DllImport("ntdll.dll")] static extern uint RtlComputeCrc32(uint parziale, byte[] dati, int lungo);

        // ------------------------------------------------------------ zip importati

        /// <summary>Sposta nel Cestino gli zip importati senza errori e restituisce la nota da mostrare.</summary>
        public override string Conclusione()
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
                    (partiMancanti ? T(" Mancano delle parti dell'esportazione.") : "") + (altriServizi ? T(" Contengono anche dati di altri servizi Google.") : "") +
                    (sconosciuti ? T(" Contengono file che non riconosco come foto o video.") : "");
            if (senzaData > 0) nota += T(" Foto e video senza la data di Google: ") + Account.N(senzaData) + T(", in \"Senza mese\" o \"Senza data\".");
            return nota;
        }

        public override string SeMancano { get { return T(" I file zip sono stati conservati."); } }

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
