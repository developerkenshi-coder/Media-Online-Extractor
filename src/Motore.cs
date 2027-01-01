using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Cryptography;
using System.Security.Principal;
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

        /// <summary>
        /// Un altro programma potrebbe aver occupato la porta al posto del motore: la password parte solo
        /// se dall'altro capo di questa stessa connessione c'è il motore. False se non è lui.
        /// </summary>
        public Task<bool> InviaPassword(string password)
        {
            return Task.Run(delegate
            {
                try
                {
                    using (var c = new TcpClient(AddressFamily.InterNetwork))
                    {
                        c.SendTimeout = c.ReceiveTimeout = 5000;
                        var motore = new IPEndPoint(IPAddress.Parse(radice.Split(':', '/')[3]), Porta);
                        c.Connect(motore);
                        if (!DelMotore(motore, (IPEndPoint)c.Client.LocalEndPoint)) return false;
                        string corpo = "password=" + Uri.EscapeDataString(password);
                        var b = Encoding.ASCII.GetBytes("POST /password HTTP/1.1\r\nHost: " + motore + "\r\nContent-Type: application/x-www-form-urlencoded\r\nContent-Length: " + corpo.Length + "\r\nConnection: close\r\n\r\n" + corpo);
                        var s = c.GetStream();
                        s.Write(b, 0, b.Length);
                        s.ReadByte(); // la risposta vuol dire che l'ha letta
                    }
                }
                catch (SocketException) { } // il motore è uscito: se ne occupa Fine
                catch (IOException) { }
                return true;
            });
        }

        bool DelMotore(IPEndPoint server, IPEndPoint client)
        {
            uint a = BitConverter.ToUInt32(server.Address.GetAddressBytes(), 0), da = BitConverter.ToUInt32(client.Address.GetAddressBytes(), 0);
            for (int giro = 0; giro < 20; giro++)
            {
                int lungo = 0;
                GetExtendedTcpTable(IntPtr.Zero, ref lungo, false, 2, 4, 0); // IPv4, connessioni con il loro processo
                lungo += 4096; // la tabella può crescere tra le due chiamate
                IntPtr t = Marshal.AllocHGlobal(lungo);
                try
                {
                    if (GetExtendedTcpTable(t, ref lungo, false, 2, 4, 0) == 0)
                        for (int i = 0, n = Marshal.ReadInt32(t); i < n; i++)
                        {
                            int r = 4 + 24 * i; // stato, indirizzo e porta locali, indirizzo e porta remoti, processo
                            if ((uint)Marshal.ReadInt32(t, r + 4) != a || PortaDi(t, r + 8) != server.Port || (uint)Marshal.ReadInt32(t, r + 12) != da || PortaDi(t, r + 16) != client.Port) continue;
                            int processo = Marshal.ReadInt32(t, r + 20);
                            if (processo != 0) return NelJob(processo);
                        }
                }
                finally { Marshal.FreeHGlobal(t); }
                Thread.Sleep(50);
            }
            return false;
        }

        static int PortaDi(IntPtr t, int dove) { return Marshal.ReadByte(t, dove) << 8 | Marshal.ReadByte(t, dove + 1); }

        bool NelJob(int processo)
        {
            IntPtr h = OpenProcess(0x1000, false, processo); // PROCESS_QUERY_LIMITED_INFORMATION
            if (h == IntPtr.Zero) return false;
            bool dentro;
            try { return IsProcessInJob(h, job, out dentro) && dentro; }
            finally { CloseHandle(h); }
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
        [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint accesso, bool eredita, int processo);
        [DllImport("kernel32.dll")] static extern bool IsProcessInJob(IntPtr processo, IntPtr job, out bool dentro);
        [DllImport("iphlpapi.dll")] static extern uint GetExtendedTcpTable(IntPtr tabella, ref int lungo, bool ordina, int famiglia, int tipo, uint riservato);
    }

    /// <summary>
    /// Cartella del motore (uno per tutti), cancellata alla chiusura, e sessione Apple di ogni account, in una
    /// cartella riservata a questo utente. La sessione è in chiaro solo mentre un motore la usa: se c'è il file
    /// cifrato vale quello, altrimenti la cartella. Alla chiusura restano solo quelle degli account ricordati.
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
        readonly object blocco = new object();
        readonly Dictionary<int, int> usi = new Dictionary<int, int>(); // motori che stanno usando ogni sessione
        FileStream guardia; // tenuto aperto: finché c'è, nessuno può cambiare o sostituire il motore
        public readonly string Radice, Exe;

        public AreaTemporanea()
        {
            Riserva(Dati);
            // resti di una chiusura brusca (il programma è unico, quindi non sono in uso), anche dove li lasciavano le versioni precedenti
            foreach (var d in Directory.GetDirectories(Dati, "motore-*").Concat(Directory.GetDirectories(Path.GetTempPath(), Prefisso + "*"))) Cancella(d);
            Radice = Path.Combine(Dati, "motore-" + Guid.NewGuid().ToString("N"));
            Exe = Path.Combine(Radice, "icloudpd.exe");
            Directory.CreateDirectory(Radice);
        }

        /// <summary>Cartella accessibile solo a questo utente, a Windows e agli amministratori.</summary>
        static void Riserva(string dir)
        {
            Directory.CreateDirectory(dir);
            var regole = new DirectorySecurity();
            regole.SetAccessRuleProtection(true, false);
            foreach (var chi in new[] { WindowsIdentity.GetCurrent().User, new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null), new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null) })
                regole.AddAccessRule(new FileSystemAccessRule(chi, FileSystemRights.FullControl, InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit, PropagationFlags.None, AccessControlType.Allow));
            try { Directory.SetAccessControl(dir, regole); }
            catch (UnauthorizedAccessException) { } // restano i permessi di Windows, che già escludono gli altri utenti
            catch (IOException) { }
        }

        public string Cartella(int numero) { return Path.Combine(Radice, "account" + numero); }
        public string Sessione(int numero) { return Path.Combine(Dati, "account" + numero); }
        public string Temp(int numero) { return Path.Combine(Cartella(numero), "tmp"); }

        string Cifrata(int numero) { return Sessione(numero) + ".dat"; }

        /// <summary>Apre la sessione dell'account e controlla il motore, estratto la prima volta. Ogni chiamata riuscita vuole poi Rilascia.</summary>
        public void Prepara(int numero)
        {
            lock (blocco)
            {
                Directory.CreateDirectory(Temp(numero));
                if (guardia == null)
                {
                    using (var r = Motore()) using (var f = File.Create(Exe)) r.CopyTo(f);
                    guardia = new FileStream(Exe, FileMode.Open, FileAccess.Read, FileShare.Read);
                }
                guardia.Position = 0;
                using (var r = Motore())
                    if (!Impronta(guardia).SequenceEqual(Impronta(r))) throw new InvalidDataException("icloudpd.exe");

                int n;
                usi.TryGetValue(numero, out n);
                if (n == 0 && File.Exists(Cifrata(numero)))
                {
                    Cancella(Sessione(numero));
                    if (Memoria.Decifra(Sessione(numero))) File.Delete(Cifrata(numero));
                }
                Directory.CreateDirectory(Sessione(numero));
                usi[numero] = n + 1;
            }
        }

        static Stream Motore() { return Assembly.GetExecutingAssembly().GetManifestResourceStream("motore.exe"); }
        static byte[] Impronta(Stream s) { using (var h = new SHA256CryptoServiceProvider()) return h.ComputeHash(s); }

        /// <summary>Un motore si è fermato: se era l'ultimo dell'account, la sessione torna cifrata.</summary>
        public void Rilascia(int numero)
        {
            lock (blocco) if (--usi[numero] == 0) Cifra(numero);
        }

        public void NuovaSessione(int numero)
        {
            lock (blocco)
            {
                Cancella(Sessione(numero));
                File.Delete(Cifrata(numero));
            }
        }

        public void Rimuovi(int numero) { Cancella(Cartella(numero)); }

        /// <summary>All'avvio: cifra le sessioni rimaste in chiaro dopo una chiusura brusca e cancella quelle degli account non ricordati.</summary>
        public void TieniSessioni(IEnumerable<int> numeri)
        {
            var tenute = new HashSet<string>(numeri.Select(Sessione), StringComparer.OrdinalIgnoreCase);
            foreach (var f in Directory.GetFiles(Dati, "account*.dat")) if (!tenute.Contains(Path.ChangeExtension(f, null))) File.Delete(f);
            foreach (var d in Directory.GetDirectories(Dati, "account*"))
                if (!tenute.Contains(d) || File.Exists(d + ".dat") || Memoria.Cifra(d)) Cancella(d);
        }

        /// <summary>Della sessione resta solo la copia cifrata.</summary>
        public void Cifra(int numero)
        {
            lock (blocco)
            {
                string d = Sessione(numero);
                if (Directory.Exists(d) && Memoria.Cifra(d)) Cancella(d);
            }
        }

        public void Elimina()
        {
            lock (blocco) if (guardia != null) guardia.Dispose();
            Cancella(Radice);
        }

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