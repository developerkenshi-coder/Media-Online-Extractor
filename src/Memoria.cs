using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Web.Script.Serialization;

namespace MediaOnlineExtractor
{
    /// <summary>Quello che si conserva di un account ricordato. La password non c'è, di proposito.</summary>
    public sealed class Ricordo
    {
        public int Numero;
        public string Email, Destinazione;
        public Servizio Servizio;
        public bool OgniOra;
    }

    /// <summary>Elenco degli account ricordati, in account.json.</summary>
    public static class Memoria
    {
        static readonly string Percorso = Path.Combine(AreaTemporanea.Dati, "account.json");
        static string ultimo;

        public static List<Ricordo> Leggi(int massimo)
        {
            try
            {
                var letti = new JavaScriptSerializer().Deserialize<List<Ricordo>>(File.ReadAllText(Percorso)) ?? new List<Ricordo>();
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
            try
            {
                Directory.CreateDirectory(AreaTemporanea.Dati);
                string nuovo = Percorso + ".nuovo";
                File.WriteAllText(nuovo, testo);
                if (File.Exists(Percorso)) File.Replace(nuovo, Percorso, null); else File.Move(nuovo, Percorso);
                ultimo = testo;
                return true;
            }
            catch (IOException) { return false; }
            catch (UnauthorizedAccessException) { return false; }
        }
    }
}
