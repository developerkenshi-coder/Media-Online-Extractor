using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Security.Cryptography;
using System.Web.Script.Serialization;

namespace MediaOnlineExtractor
{
    public enum Tipo { Tutto, SoloFoto, SoloVideo }

    /// <summary>Che cosa scaricare di un account.</summary>
    public sealed class Scelte
    {
        public const string Libreria = "lib:", Album = "alb:";

        public Tipo Tipo;
        /// <summary>Giorni nel formato aaaa-mm-gg, compresi; null senza limite.</summary>
        public string Dal, Al;
        /// <summary>"" per tutta la libreria personale, "lib:nome" per una condivisa, "alb:nome" per un album.</summary>
        public List<string> Fonti = new List<string> { "" };
        /// <summary>Scrive nei JPEG data, posizione e descrizione quando mancano.</summary>
        public bool Completa = true;
        /// <summary>Google: importa da sé le esportazioni nuove.</summary>
        public bool Automatico;

        public Scelte Copia()
        {
            var c = (Scelte)MemberwiseClone();
            c.Fonti = new List<string>(Fonti);
            return c;
        }

        public bool TuttaLaLibreria { get { return Fonti.Count == 1 && Fonti[0] == ""; } }
    }

    /// <summary>Quello che si conserva di un account ricordato. La password non c'è, di proposito.</summary>
    public sealed class Ricordo
    {
        public int Numero, Minuti;
        public string Email, Destinazione;
        public Servizio Servizio;
        public Scelte Scelte;
        public bool Adp, Riprendi;
        public List<string> Zip;
        public string IdTelefono;
    }

    public sealed class Impostazioni
    {
        /// <summary>"" come Windows, "chiaro" o "scuro".</summary>
        public string Tema = "";
        /// <summary>"" come Windows, "it" o "en".</summary>
        public string Lingua = "";
    }

    /// <summary>Account ricordati, impostazioni e sessioni cifrate, nella cartella dei dati.</summary>
    public static class Memoria
    {
        static readonly string FileAccount = Path.Combine(AreaTemporanea.Dati, "account.json");
        static readonly string FileImpostazioni = Path.Combine(AreaTemporanea.Dati, "impostazioni.json");
        static string ultimo;

        public static List<Ricordo> Leggi(int massimo)
        {
            try
            {
                var letti = new JavaScriptSerializer().Deserialize<List<Ricordo>>(File.ReadAllText(FileAccount)) ?? new List<Ricordo>();
                return letti.Where(r => r != null && r.Numero >= 1 && r.Numero <= massimo && !string.IsNullOrWhiteSpace(r.Email))
                    .GroupBy(r => r.Numero).Select(g => g.First()).ToList();
            }
            catch (Exception) { return new List<Ricordo>(); } // manca o è rovinato: si accede di nuovo
        }

        /// <summary>Scrive solo se è cambiato qualcosa. False se il disco non lo permette.</summary>
        public static bool Scrivi(List<Ricordo> ricordi)
        {
            string testo = new JavaScriptSerializer().Serialize(ricordi);
            if (testo == ultimo) return true;
            if (!Sostituisci(FileAccount, f => File.WriteAllText(f, testo))) return false;
            ultimo = testo;
            return true;
        }

        public static Impostazioni LeggiImpostazioni()
        {
            try { return new JavaScriptSerializer().Deserialize<Impostazioni>(File.ReadAllText(FileImpostazioni)) ?? new Impostazioni(); }
            catch (Exception) { return new Impostazioni(); }
        }

        public static bool Scrivi(Impostazioni i) { return Sostituisci(FileImpostazioni, f => File.WriteAllText(f, new JavaScriptSerializer().Serialize(i))); }

        static bool Sostituisci(string file, Action<string> scrivi)
        {
            try
            {
                Directory.CreateDirectory(AreaTemporanea.Dati);
                string nuovo = file + ".nuovo";
                scrivi(nuovo);
                if (File.Exists(file)) File.Replace(nuovo, file, null); else File.Move(nuovo, file);
                return true;
            }
            catch (IOException) { return false; }
            catch (UnauthorizedAccessException) { return false; }
        }

        // ------------------------------------------------------------ sessioni cifrate

        /// <summary>Chiude la sessione in un file leggibile solo da questo utente di Windows. False se non ci riesce.</summary>
        public static bool Cifra(string cartella)
        {
            try
            {
                using (var m = new MemoryStream())
                {
                    using (var z = new ZipArchive(m, ZipArchiveMode.Create, true))
                        foreach (var f in Directory.GetFiles(cartella))
                            using (var a = z.CreateEntry(Path.GetFileName(f)).Open())
                            {
                                var b = File.ReadAllBytes(f);
                                a.Write(b, 0, b.Length);
                            }
                    var cifrato = ProtectedData.Protect(m.ToArray(), null, DataProtectionScope.CurrentUser);
                    return Sostituisci(cartella + ".dat", f => File.WriteAllBytes(f, cifrato));
                }
            }
            catch (Exception) { return false; } // resta la cartella in chiaro: meglio che perdere l'accesso
        }

        /// <summary>False se il file manca, è rovinato o è di un altro utente: si accede di nuovo.</summary>
        public static bool Decifra(string cartella)
        {
            try
            {
                var b = ProtectedData.Unprotect(File.ReadAllBytes(cartella + ".dat"), null, DataProtectionScope.CurrentUser);
                Directory.CreateDirectory(cartella);
                using (var z = new ZipArchive(new MemoryStream(b)))
                    foreach (var v in z.Entries)
                        using (var da = v.Open())
                        using (var a = File.Create(Path.Combine(cartella, Path.GetFileName(v.FullName)))) da.CopyTo(a);
                return true;
            }
            catch (Exception) { return false; }
        }
    }
}
