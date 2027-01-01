using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;
using Microsoft.Win32;

namespace MediaOnlineExtractor
{
    /// <summary>Riconosce dal DNS chi gestisce la posta di un dominio. Parte solo il nome del dominio, mai l'indirizzo.</summary>
    public static class Dominio
    {
        /// <summary>Null se il dominio non è né di Google né di iCloud, o se il DNS non risponde.</summary>
        public static Servizio? Riconosci(string dominio)
        {
            IntPtr lista;
            if (DnsQuery(dominio, 15, 0, IntPtr.Zero, out lista, IntPtr.Zero) != 0) return null; // 15 = record MX
            try
            {
                // DNS_RECORD a 64 bit: successivo a 0, tipo a 16, dati a 32 (per MX, il nome del server)
                for (IntPtr r = lista; r != IntPtr.Zero; r = Marshal.ReadIntPtr(r))
                {
                    if (Marshal.ReadInt16(r, 16) != 15) continue;
                    string server = Marshal.PtrToStringUni(Marshal.ReadIntPtr(r, 32)) ?? "";
                    if (Regex.IsMatch(server, @"(^|\.)(google|googlemail)\.com\.?$", RegexOptions.IgnoreCase)) return Servizio.Google;
                    if (Regex.IsMatch(server, @"(^|\.)icloud\.com\.?$", RegexOptions.IgnoreCase)) return Servizio.ICloud;
                }
                return null;
            }
            finally { DnsRecordListFree(lista, 1); }
        }

        [DllImport("dnsapi.dll", EntryPoint = "DnsQuery_W", CharSet = CharSet.Unicode)] static extern int DnsQuery(string nome, ushort tipo, uint opzioni, IntPtr extra, out IntPtr lista, IntPtr riservato);
        [DllImport("dnsapi.dll")] static extern void DnsRecordListFree(IntPtr lista, int tipo);
    }

    /// <summary>Avvio con Windows, per il solo utente corrente.</summary>
    public static class Avvio
    {
        public const string Nascosto = "--background";
        const string Chiave = @"Software\Microsoft\Windows\CurrentVersion\Run";
        static readonly string Nome = Path.GetFileName(AreaTemporanea.Dati);
        static string Comando { get { return "\"" + Assembly.GetExecutingAssembly().Location + "\" " + Nascosto; } }

        public static bool Attivo
        {
            get { using (var k = Registry.CurrentUser.OpenSubKey(Chiave)) return k != null && k.GetValue(Nome) != null; }
            set
            {
                using (var k = Registry.CurrentUser.CreateSubKey(Chiave))
                    if (value) k.SetValue(Nome, Comando); else k.DeleteValue(Nome, false);
            }
        }

        /// <summary>Il programma è un solo file e può essere stato spostato.</summary>
        public static void Aggiorna() { if (Attivo) Attivo = true; }
    }

    /// <summary>Registro su file, per capire che cosa è successo mentre nessuno guardava.</summary>
    public static class Registro
    {
        public static readonly string Percorso = Path.Combine(AreaTemporanea.Dati, "registro.txt");
        static readonly object blocco = new object();

        public static void Scrivi(int account, string riga)
        {
            lock (blocco)
            {
                try
                {
                    Directory.CreateDirectory(AreaTemporanea.Dati);
                    var f = new FileInfo(Percorso);
                    if (f.Exists && f.Length > 5000000)
                    {
                        File.Delete(Percorso + ".vecchio");
                        File.Move(Percorso, Percorso + ".vecchio");
                    }
                    File.AppendAllText(Percorso, DateTime.Now.ToString("s") + " [" + account + "] " + riga + Environment.NewLine);
                }
                catch (IOException) { } // il registro non deve mai fermare un download
                catch (UnauthorizedAccessException) { }
            }
        }
    }

    public static class Aggiornamenti
    {
        public const string Pagina = "https://github.com/developerkenshi-coder/Media-Online-Extractor/releases/latest";
        const string Indirizzo = "https://api.github.com/repos/developerkenshi-coder/Media-Online-Extractor/releases/latest";

        public static Version Attuale { get { return Assembly.GetExecutingAssembly().GetName().Version; } }

        /// <summary>La versione pubblicata, se è più recente di questa; altrimenti null.</summary>
        public static string Cerca()
        {
            try
            {
                string da = Indirizzo;
#if PROVA
                da = Environment.GetEnvironmentVariable("FINTO_AGGIORNAMENTO");
                if (da == null) return null;
#endif
                ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
                using (var w = new WebClient())
                {
                    w.Headers[HttpRequestHeader.UserAgent] = "MediaOnlineExtractor"; // GitHub lo pretende
                    var d = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(w.DownloadString(da));
                    var v = Version.Parse(((string)d["tag_name"]).TrimStart('v'));
                    return new Version(v.Major, v.Minor, Math.Max(0, v.Build), 0) > Attuale ? v.ToString() : null;
                }
            }
            catch (Exception) { return null; } // senza rete si riprova al prossimo avvio
        }
    }
}
