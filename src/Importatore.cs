using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;

namespace MediaOnlineExtractor
{
    /// <summary>L'importazione si è dovuta fermare; il messaggio è per l'utente.</summary>
    public sealed class Interrotta : Exception { public Interrotta(string messaggio) : base(messaggio) { } }

    /// <summary>Copia foto e video in Anno\Mese da una fonte collegata a questo computer: zip di Takeout o telefono.</summary>
    public abstract class Importatore
    {
        const string Parziale = ".takeout-part";

        protected static readonly HashSet<string> TipiVideo = Tipi("mp4 mov m4v avi mkv webm 3gp 3g2 mpg mpeg mpe mts m2ts m2t ts wmv asf flv divx vob mod tod insv 360 mp");
        protected static readonly HashSet<string> TipiFoto = Tipi("jpg jpeg jpe png gif bmp webp heic heif avif jxl tif tiff dng cr2 cr3 crw nef nrw arw srf sr2 orf rw2 raf pef srw rwl raw x3f gpr insp ico");
        static readonly Regex RxRiservato = new Regex(@"^(con|prn|aux|nul|com\d|lpt\d)(\.|$)", RegexOptions.IgnoreCase);

        protected volatile bool annullato;
        protected int senzaData;
        Importati importati;

        public readonly List<string> Errori = new List<string>();
        public volatile int Totale, Video, Fatti, Salvati, Falliti;
        public volatile string FileCorrente = "";
        public volatile bool DiscoPieno;
        /// <summary>Spazio occupato da foto e video una volta copiati.</summary>
        public long Byte;
        /// <summary>Quello che l'utente deve sapere prima di importare.</summary>
        public string Avvertenza { get; protected set; }
        /// <summary>Per il registro: com'è andata la lettura dell'elenco.</summary>
        public string Dettagli { get; protected set; }
        /// <summary>Da aggiungere alla nota quando qualche file non è riuscito.</summary>
        public abstract string SeMancano { get; }

        protected static string T(string testo) { return Testi.T(testo); }

        protected static HashSet<string> Tipi(string elenco) { return new HashSet<string>(elenco.Split(' ').Select(t => "." + t), StringComparer.OrdinalIgnoreCase); }

        /// <summary>Legge l'elenco senza copiare nulla.</summary>
        public abstract void Conta();
        public abstract void Importa(string destinazione, bool completa);
        /// <summary>A importazione riuscita: fa pulizia e restituisce la nota da mostrare.</summary>
        public abstract string Conclusione();

        public void Annulla() { annullato = true; }

        protected void Importa<V>(IEnumerable<V> voci, Func<V, string> nome, string destinazione, Action<V> salva)
        {
            importati = new Importati();
            try
            {
                try { foreach (var f in Directory.GetFiles(destinazione, "*" + Parziale + "*", SearchOption.AllDirectories)) File.Delete(f); } // resti di un'interruzione
                catch (UnauthorizedAccessException) { }
                foreach (var v in voci)
                {
                    if (annullato) return;
                    try { salva(v); }
                    catch (OperationCanceledException) { return; }
                    catch (Interrotta) { throw; }
                    catch (Exception ex)
                    {
                        Errori.Add(nome(v) + ": " + ex.Message);
                        int codice = ex.HResult & 0xFFFF;
                        if (ex is IOException && (codice == 112 || codice == 39)) { DiscoPieno = true; return; }
                        Falliti++;
                    }
                    Fatti++;
                }
            }
            finally { importati.Scrivi(); }
        }

        /// <summary>Con cartella null la foto può stare ovunque nella destinazione.</summary>
        protected bool GiaImportata(string chiave, string cartella, string destinazione) { return importati.Contiene(chiave, cartella, destinazione); }

        /// <summary>La copia intatta di questa foto che un'importazione precedente ha lasciato fuori dai mesi; null se non c'è.</summary>
        protected string SenzaMese(string chiave, string destinazione) { return importati.FuoriDaiMesi(chiave, destinazione); }

        protected static string NuovoParziale(string destinazione) { return Path.Combine(destinazione, Guid.NewGuid().ToString("N") + Parziale); }

        protected static string CartellaMese(string destinazione, DateTime utc)
        {
            var locale = utc.ToLocalTime();
            return Path.Combine(destinazione, locale.ToString("yyyy", CultureInfo.InvariantCulture), locale.ToString("MM", CultureInfo.InvariantCulture));
        }

        /// <summary>Dà al file copiato data, cartella e nome definitivi, senza mai sovrascriverne un altro.</summary>
        protected void Deposita(string parziale, string nome, DateTime? data, string cartella, string chiave)
        {
            if (data != null)
            {
                try { File.SetCreationTimeUtc(parziale, data.Value); File.SetLastWriteTimeUtc(parziale, data.Value); }
                catch (ArgumentOutOfRangeException) { } // data che il disco non sa rappresentare
            }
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

        /// <summary>I nomi arrivano da fuori: niente percorsi, caratteri vietati o nomi riservati di Windows.</summary>
        internal static string Pulisci(string nome)
        {
            var vietati = Path.GetInvalidFileNameChars();
            string p = new string(nome.Select(c => vietati.Contains(c) ? '_' : c).ToArray()).TrimEnd('.', ' ');
            if (p.Length == 0 || RxRiservato.IsMatch(p)) p = "_" + p;
            string tipo = Path.GetExtension(p);
            return p.Length <= 180 || tipo.Length > 20 ? p.Substring(0, Math.Min(p.Length, 180)) : p.Substring(0, 180 - tipo.Length) + tipo;
        }

        /// <summary>
        /// Foto già importate, riconosciute dalla chiave di chi le importa: una seconda importazione non deve rileggerle.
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
                return Trova(chiave, destinazione).Any(f => cartella == null || string.Equals(Path.GetDirectoryName(f), cartella, StringComparison.OrdinalIgnoreCase));
            }

            public string FuoriDaiMesi(string chiave, string destinazione)
            {
                return Trova(chiave, destinazione).FirstOrDefault(f => !Regex.IsMatch(Path.GetFileName(Path.GetDirectoryName(f)), "^[0-9]{2}$"));
            }

            IEnumerable<string> Trova(string chiave, string destinazione)
            {
                List<string[]> l;
                if (!note.TryGetValue(chiave, out l)) return new string[0];
                return l.Where(r => r[1].StartsWith(destinazione.TrimEnd('\\') + "\\", StringComparison.OrdinalIgnoreCase) && Firma(r[1]) == r[2] + "\t" + r[3]).Select(r => r[1]);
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
    }
}
