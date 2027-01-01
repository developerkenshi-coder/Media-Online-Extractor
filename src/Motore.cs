using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

namespace MediaOnlineExtractor
{
    /// <summary>Stato letto da icloudpd (GET /api/status).</summary>
    public sealed class StatoMotore
    {
        public string State;
        public string Error;
        public int Count;
        public int Counter;
        public int WaitingSeconds;
    }

    /// <summary>
    /// Una esecuzione di icloudpd. La password passa solo dalla sua interfaccia locale
    /// mai dalla riga di comando; il codice 2FA dal suo standard input,
    /// perché solo la modalità "console" permette anche di chiedere il codice via SMS.
    /// </summary>
    public sealed class Motore : IDisposable
    {
        const int Porta = 8080; // fissa in icloudpd

        /// <summary>
        /// La porta di icloudpd non si può cambiare, l'indirizzo sì: ogni account usa il suo
        /// 127.0.0.N, sempre raggiungibile solo da questo computer, e i motori lavorano insieme.
        /// </summary>
        public static string Indirizzo(int numero) { return "127.0.0." + numero; }
        readonly string radice;

        readonly Process process;
        readonly IntPtr job;
        bool disposed;

        /// <summary>Riga completa scritta dal motore (thread secondario).</summary>
        public event Action<string> Riga;
        /// <summary>Domanda in attesa di risposta, senza a capo (thread secondario).</summary>
        public event Action<string> Domanda;
        public Task<int> Fine { get; private set; }

        public static bool PortaLibera(int numero)
        {
            var l = new TcpListener(IPAddress.Parse(Indirizzo(numero)), Porta);
            l.ExclusiveAddressUse = true;
            try { l.Start(); return true; }
            catch (SocketException) { return false; }
            finally { l.Stop(); }
        }

        public Motore(int numero, string exe, string tempDir, IEnumerable<string> args)
        {
            radice = "http://" + Indirizzo(numero) + ":" + Porta;
            var psi = new ProcessStartInfo(exe, Unisci(args));
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.RedirectStandardInput = true;
            psi.RedirectStandardOutput = true;
            psi.RedirectStandardError = true;
            psi.StandardOutputEncoding = new UTF8Encoding(false);
            psi.StandardErrorEncoding = new UTF8Encoding(false);
            psi.WorkingDirectory = tempDir;
            psi.EnvironmentVariables["TEMP"] = tempDir;
            psi.EnvironmentVariables["TMP"] = tempDir;
            psi.EnvironmentVariables["PYTHONUTF8"] = "1";

            process = new Process();
            process.StartInfo = psi;
            job = CreaJob();
        }

        public void Avvia()
        {
            process.Start();
            AssignProcessToJobObject(job, process.Handle);
            var t1 = Task.Factory.StartNew(LeggiUscita, TaskCreationOptions.LongRunning);
            var t2 = Task.Factory.StartNew(LeggiErrori, TaskCreationOptions.LongRunning);
            Fine = Task.Factory.StartNew(delegate
            {
                process.WaitForExit();
                Task.WaitAll(new[] { t1, t2 }, 3000);
                return process.ExitCode;
            }, TaskCreationOptions.LongRunning);
        }

        void LeggiUscita()
        {
            var buf = new char[2048];
            var riga = new StringBuilder();
            try
            {
                int n;
                while ((n = process.StandardOutput.Read(buf, 0, buf.Length)) > 0)
                {
                    for (int i = 0; i < n; i++)
                    {
                        char c = buf[i];
                        if (c == '\r') continue;
                        if (c == '\n') { Emetti(Riga, riga.ToString()); riga.Clear(); }
                        else riga.Append(c);
                    }
                    string resto = riga.ToString();
                    if (resto.StartsWith("Please ") && resto.EndsWith(": "))
                    {
                        riga.Clear();
                        Emetti(Domanda, resto);
                    }
                }
                if (riga.Length > 0) Emetti(Riga, riga.ToString());
            }
            catch (Exception) { /* il processo è stato chiuso */ }
        }

        void LeggiErrori()
        {
            try
            {
                string r;
                while ((r = process.StandardError.ReadLine()) != null) Emetti(Riga, r);
            }
            catch (Exception) { /* il processo è stato chiuso */ }
        }

        void Emetti(Action<string> evento, string testo)
        {
            if (evento != null && !disposed) evento(testo);
        }

        public void Rispondi(string testo)
        {
            // byte diretti: StreamWriter potrebbe anteporre un BOM alla prima risposta
            var b = Encoding.ASCII.GetBytes(testo + "\n");
            try
            {
                process.StandardInput.BaseStream.Write(b, 0, b.Length);
                process.StandardInput.BaseStream.Flush();
            }
            catch (IOException) { /* il motore è uscito: se ne occupa Fine */ }
        }

        /// <summary>Null finché il motore non risponde.</summary>
        public Task<StatoMotore> LeggiStato()
        {
            return Task.Run(delegate
            {
                try
                {
                    var rq = Richiesta("/api/status", "GET");
                    using (var rs = rq.GetResponse())
                    using (var sr = new StreamReader(rs.GetResponseStream(), Encoding.UTF8))
                    {
                        var d = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(sr.ReadToEnd());
                        var p = (Dictionary<string, object>)d["progress"];
                        var s = new StatoMotore();
                        s.State = (string)d["state"];
                        s.Error = d["error"] as string;
                        s.Count = Convert.ToInt32(p["photos_count"]);
                        s.Counter = Convert.ToInt32(p["photos_counter"]);
                        s.WaitingSeconds = Convert.ToInt32(p["waiting_seconds"]);
                        return s;
                    }
                }
                catch (Exception) { return null; }
            });
        }

        public Task<bool> InviaPassword(string password)
        {
            return Post("/password", "password=" + Uri.EscapeDataString(password));
        }

        public Task<bool> Annulla() { return Post("/cancel", ""); }

        Task<bool> Post(string percorso, string corpo)
        {
            return Task.Run(delegate
            {
                try
                {
                    var rq = Richiesta(percorso, "POST");
                    rq.ContentType = "application/x-www-form-urlencoded";
                    var b = Encoding.ASCII.GetBytes(corpo);
                    rq.ContentLength = b.Length;
                    using (var s = rq.GetRequestStream()) s.Write(b, 0, b.Length);
                    using (rq.GetResponse()) return true;
                }
                catch (WebException) { return false; }
            });
        }

        HttpWebRequest Richiesta(string percorso, string metodo)
        {
            var rq = (HttpWebRequest)WebRequest.Create(radice + percorso);
            rq.Proxy = null;
            rq.Method = metodo;
            rq.Timeout = 5000;
            rq.ReadWriteTimeout = 5000;
            rq.KeepAlive = false;
            rq.ServicePoint.Expect100Continue = false;
            return rq;
        }

        /// <summary>Chiude il motore e tutti i suoi processi figli.</summary>
        public void Dispose()
        {
            if (disposed) return;
            disposed = true;
            TerminateJobObject(job, 1);
            CloseHandle(job);
            try { process.WaitForExit(3000); } catch (InvalidOperationException) { }
        }

        // ---- argomenti ----

        static string Unisci(IEnumerable<string> args)
        {
            var sb = new StringBuilder();
            foreach (var a in args)
            {
                if (sb.Length > 0) sb.Append(' ');
                sb.Append(Virgolette(a));
            }
            return sb.ToString();
        }

        /// <summary>Regole di Windows: le barre inverse prima di una virgoletta vanno raddoppiate ("D:\" compreso).</summary>
        public static string Virgolette(string a)
        {
            if (a.Length > 0 && a.IndexOfAny(new[] { ' ', '\t', '"' }) < 0) return a;
            var sb = new StringBuilder("\"");
            int barre = 0;
            foreach (char c in a)
            {
                if (c == '\\') { barre++; continue; }
                if (c == '"') sb.Append('\\', barre * 2 + 1); else sb.Append('\\', barre);
                barre = 0;
                sb.Append(c);
            }
            sb.Append('\\', barre * 2).Append('"');
            return sb.ToString();
        }

        // ---- job object: se il programma si chiude, si chiude anche il motore ----

        static IntPtr CreaJob()
        {
            IntPtr h = CreateJobObject(IntPtr.Zero, null);
            var info = new JOBOBJECT_EXTENDED_LIMIT_INFORMATION();
            info.Basic.LimitFlags = 0x2000; // KILL_ON_JOB_CLOSE
            int len = Marshal.SizeOf(info);
            IntPtr p = Marshal.AllocHGlobal(len);
            try
            {
                Marshal.StructureToPtr(info, p, false);
                SetInformationJobObject(h, 9, p, (uint)len);
            }
            finally { Marshal.FreeHGlobal(p); }
            return h;
        }

        [StructLayout(LayoutKind.Sequential)]
        struct JOBOBJECT_BASIC_LIMIT_INFORMATION
        {
            public long PerProcessUserTimeLimit, PerJobUserTimeLimit;
            public uint LimitFlags;
            public UIntPtr MinimumWorkingSetSize, MaximumWorkingSetSize;
            public uint ActiveProcessLimit;
            public UIntPtr Affinity;
            public uint PriorityClass, SchedulingClass;
        }
        [StructLayout(LayoutKind.Sequential)]
        struct JOBOBJECT_EXTENDED_LIMIT_INFORMATION
        {
            public JOBOBJECT_BASIC_LIMIT_INFORMATION Basic;
            public ulong R1, R2, R3, R4, R5, R6; // IO_COUNTERS
            public UIntPtr ProcessMemoryLimit, JobMemoryLimit, PeakProcessMemoryUsed, PeakJobMemoryUsed;
        }
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr a, string n);
        [DllImport("kernel32.dll")] static extern bool SetInformationJobObject(IntPtr h, int c, IntPtr p, uint l);
        [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr h, IntPtr p);
        [DllImport("kernel32.dll")] static extern bool TerminateJobObject(IntPtr h, uint c);
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    }

    /// <summary>
    /// Cartella temporanea con il motore (uno per tutti), cancellata alla chiusura, e cartella dei dati
    /// con la sessione Apple di ogni account: alla chiusura restano solo quelle degli account ricordati, cifrate.
    /// </summary>
    public sealed class AreaTemporanea
    {
#if PROVA
        internal const string Prefisso = "MediaOnlineExtractorProva-"; // la prova non tocca un programma vero aperto
        const string NomeDati = "Media Online Extractor Prova";
#else
        internal const string Prefisso = "MediaOnlineExtractor-";
        const string NomeDati = "Media Online Extractor";
#endif
        public static readonly string Dati = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), NomeDati);
        readonly object estrazione = new object();
        public readonly string Radice, Exe;

        public AreaTemporanea()
        {
            string tmp = Path.GetTempPath();
            // resti di una chiusura brusca (il programma è unico, quindi non sono in uso)
            foreach (var d in Directory.GetDirectories(tmp, Prefisso + "*")) Cancella(d);
            Radice = Path.Combine(tmp, Prefisso + Guid.NewGuid().ToString("N"));
            Exe = Path.Combine(Radice, "icloudpd.exe");
            Directory.CreateDirectory(Radice);
        }

        public string Cartella(int numero) { return Path.Combine(Radice, "account" + numero); }
        public string Sessione(int numero) { return Path.Combine(Dati, "account" + numero); }
        public string Temp(int numero) { return Path.Combine(Cartella(numero), "tmp"); }

        /// <summary>Crea le cartelle dell'account ed estrae il motore la prima volta.</summary>
        public void Prepara(int numero)
        {
            Directory.CreateDirectory(Sessione(numero));
            Directory.CreateDirectory(Temp(numero));
            lock (estrazione)
            {
                if (File.Exists(Exe)) return;
                string parziale = Exe + ".part";
                using (var r = Assembly.GetExecutingAssembly().GetManifestResourceStream("motore.exe"))
                using (var f = File.Create(parziale)) r.CopyTo(f);
                File.Move(parziale, Exe);
            }
        }

        public void NuovaSessione(int numero)
        {
            Cancella(Sessione(numero));
            if (File.Exists(Sessione(numero) + ".dat")) File.Delete(Sessione(numero) + ".dat");
        }

        public void Rimuovi(int numero) { Cancella(Cartella(numero)); }

        /// <summary>Apre le sessioni degli account ricordati e cancella quelle rimaste da una chiusura brusca.</summary>
        public void TieniSessioni(IEnumerable<int> numeri)
        {
            if (!Directory.Exists(Dati)) return;
            var tenute = new HashSet<string>(numeri.Select(Sessione), StringComparer.OrdinalIgnoreCase);
            foreach (var d in Directory.GetDirectories(Dati, "account*")) if (!tenute.Contains(d)) Cancella(d);
            foreach (var f in Directory.GetFiles(Dati, "account*.dat")) if (!tenute.Contains(Path.ChangeExtension(f, null))) File.Delete(f);
            // dopo una chiusura brusca c'è già la cartella, più recente del file cifrato
            foreach (var d in tenute) if (!Directory.Exists(d)) Memoria.Decifra(d);
        }

        /// <summary>Alla chiusura: della sessione resta solo la copia cifrata.</summary>
        public void Cifra(int numero)
        {
            string d = Sessione(numero);
            if (Directory.Exists(d) && Memoria.Cifra(d)) Cancella(d);
        }

        public void Elimina() { Cancella(Radice); }

        static void Cancella(string dir)
        {
            // i file del motore restano bloccati per qualche istante dopo la sua chiusura
            for (int i = 0; i < 15 && Directory.Exists(dir); i++)
            {
                try { Directory.Delete(dir, true); return; }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
                Thread.Sleep(200);
            }
        }
    }
}