using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace MediaOnlineExtractor
{
    /// <summary>Un telefono collegato con il cavo.</summary>
    public sealed class Dispositivo
    {
        public string Id, Nome;
        /// <summary>Falso se è bloccato, se non ha ancora autorizzato il computer o se lo sta già usando un'altra riga.</summary>
        public bool Leggibile;
    }

    /// <summary>
    /// Foto e video di un telefono Android o di un iPhone collegato con il cavo, copiati così come sono.
    /// Il telefono viene aperto in sola lettura: qui non c'è nulla che possa cancellare o modificare.
    /// </summary>
    public sealed class Telefono : Importatore
    {
        // su Android le foto stanno in queste cartelle, sulla memoria interna e sulla scheda
        static readonly Regex RxFoto = new Regex("^(DCIM|Pictures|Movies|Download)(/|$)", RegexOptions.IgnoreCase);
        // le app di messaggi le tengono più in fondo, accanto a cose che non interessano
        static readonly Regex RxPassaggio = new Regex("^(Android(/media(/.*)?)?|(WhatsApp|WhatsApp Business|Telegram)(/.*)?)$", RegexOptions.IgnoreCase);
        static readonly Regex RxMessaggi = new Regex("(^|/)[^/]+ (Images|Video)(/|$)", RegexOptions.IgnoreCase);

        sealed class Media
        {
            public Voce Voce;
            public string Percorso, Tipo;
        }

        readonly string id;
        readonly bool apple;
        readonly List<Media> media = new List<Media>();
        ITelefono telefono;
        int illeggibili;

        public Telefono(string dispositivo)
        {
            id = dispositivo;
            apple = id.IndexOf("vid_05ac", StringComparison.OrdinalIgnoreCase) >= 0;
        }

        /// <summary>I telefoni collegati. Quelli in uso non vengono disturbati.</summary>
        public static List<Dispositivo> Cerca(ICollection<string> inUso)
        {
            var trovati = Elenco();
            foreach (var d in trovati.Where(x => !inUso.Contains(x.Id)))
                try { using (var t = Collega(d.Id)) d.Leggibile = t.Figli(Wpd.Radice).Count > 0; } // da bloccato non mostra nessuna memoria
                catch (Exception) { } // si riprova alla prossima ricerca
            return trovati;
        }

        static List<Dispositivo> Elenco()
        {
#if PROVA
            if (Finto.Cartella != null) return Finto.Elenco();
#endif
            return Wpd.Elenco();
        }

        static ITelefono Collega(string id)
        {
#if PROVA
            if (Finto.Cartella != null) return new Finto(id);
#endif
            return new Wpd(id);
        }

        static Interrotta Scollegato() { return new Interrotta(T("Il telefono non è più raggiungibile. Ricollegalo e sbloccalo, poi riprova.")); }

        bool Vivo()
        {
            try { return telefono != null && telefono.Figli(Wpd.Radice).Count > 0; }
            catch (Exception) { return false; }
        }

        void Scollega()
        {
            if (telefono != null) telefono.Dispose();
            telefono = null;
        }

        // ------------------------------------------------------------ elenco

        public override void Conta()
        {
            Scollega();
            media.Clear();
            Errori.Clear();
            illeggibili = 0;
            List<Voce> memorie;
            try { telefono = Collega(id); memorie = telefono.Figli(Wpd.Radice); }
            catch (Exception ex) { Errori.Add(ex.ToString()); throw Scollegato(); }
            if (memorie.Count == 0) throw Scollegato();

            var cartelle = new Stack<KeyValuePair<string, string>>(memorie.Select(m => new KeyValuePair<string, string>(m.Id, "")));
            while (cartelle.Count > 0)
            {
                var c = cartelle.Pop();
                bool qui = apple || RxFoto.IsMatch(c.Value) || RxMessaggi.IsMatch(c.Value);
                List<Voce> figli;
                try { figli = telefono.Figli(c.Key); }
                catch (Exception ex) { figli = new List<Voce> { new Voce { Errore = ex.Message } }; }
                foreach (var v in figli)
                {
                    if (annullato) throw new OperationCanceledException();
                    if (v.Errore != null)
                    {
                        if (!Vivo()) throw Scollegato();
                        if (qui) { illeggibili++; Errori.Add(c.Value + ": " + v.Errore); }
                        continue;
                    }
                    if (v.Nome.StartsWith(".")) continue; // miniature, cestino e stati di WhatsApp
                    string percorso = (c.Value.Length == 0 ? "" : c.Value + "/") + v.Nome;
                    string tipo = Path.GetExtension(Pulisci(v.Nome));
                    if (v.Cartella)
                    {
                        if (apple || RxFoto.IsMatch(percorso) || RxPassaggio.IsMatch(percorso)) cartelle.Push(new KeyValuePair<string, string>(v.Id, percorso));
                    }
                    else if (qui && (TipiFoto.Contains(tipo) || TipiVideo.Contains(tipo))) media.Add(new Media { Voce = v, Percorso = percorso, Tipo = tipo });
                }
            }
            Totale = media.Count;
            Video = media.Count(m => TipiVideo.Contains(m.Tipo));
            Byte = media.Sum(m => m.Voce.Peso);
            Avvertenza = T("Tieni il telefono collegato e sbloccato fino alla fine. Viene solo letto: non cancello e non cambio nulla.") + " " + (apple
                ? T("Con \"Ottimizza spazio\" gli originali stanno su iCloud e qui possono mancare: per quelli aggiungi l'account iCloud.")
                : T("Le foto tolte con \"Libera spazio\" di Google Foto non sono più sul telefono."));
        }

        // ------------------------------------------------------------ copia

        public override void Importa(string destinazione, bool completa)
        {
            try
            {
                if (!Vivo()) Conta(); // finché il collegamento è lo stesso, l'elenco appena letto vale ancora
                Falliti = illeggibili;
                Importa(media, m => m.Percorso, destinazione, m => Salva(m, destinazione));
            }
            finally { Scollega(); }
        }

        void Salva(Media m, string destinazione)
        {
            string nome = FileCorrente = Pulisci(m.Voce.Nome);
            string chiave = "tel|" + Regex.Replace(m.Percorso, @"\p{C}", "_") + "|" + m.Voce.Peso + "|" + (m.Voce.Data == null ? 0 : m.Voce.Data.Value.Ticks);
            if (GiaImportata(chiave, null, destinazione)) return;

            string parziale = NuovoParziale(destinazione);
            try
            {
                try { Ricevi(m.Voce, parziale); }
                catch (OperationCanceledException) { throw; }
                catch (Exception) { if (!Vivo()) throw Scollegato(); throw; }
                DateTime? data = Metadati.Data(parziale, m.Tipo) ?? (m.Voce.Data == null ? (DateTime?)null : m.Voce.Data.Value.ToUniversalTime());
                Deposita(parziale, nome, data, data == null ? Path.Combine(destinazione, T("Senza data")) : CartellaMese(destinazione, data.Value), chiave);
            }
            finally { File.Delete(parziale); }
        }

        void Ricevi(Voce v, string file)
        {
            using (var a = new FileStream(file, FileMode.Create, FileAccess.Write, FileShare.None))
            {
                telefono.Leggi(v.Id, delegate(byte[] b, int n)
                {
                    if (annullato) throw new OperationCanceledException();
                    a.Write(b, 0, n);
                });
                // oltre i 4 GB alcuni telefoni non dicono la dimensione
                if (v.Peso != 0 && v.Peso != uint.MaxValue && a.Length != v.Peso) throw new InvalidDataException(T("il telefono ha inviato un file incompleto o convertito"));
            }
        }

        public override string SeMancano { get { return apple ? T(" Su iPhone scegli \"Mantieni originali\" nelle impostazioni di Foto, in fondo.") : ""; } }

        public override string Conclusione()
        {
            return T("Puoi scollegare il telefono: lì non è cambiato nulla.") + (senzaData > 0 ? T(" Foto e video senza data: ") + Account.N(senzaData) + T(", in \"Senza data\".") : "");
        }
    }

    // ------------------------------------------------------------ accesso al telefono

    /// <summary>File o cartella sul telefono. Con Errore non si è potuto sapere che cos'è.</summary>
    sealed class Voce
    {
        public string Id, Nome, Errore;
        public bool Cartella;
        public long Peso;
        /// <summary>Ora locale.</summary>
        public DateTime? Data;
    }

    interface ITelefono : IDisposable
    {
        List<Voce> Figli(string id);
        void Leggi(string id, Action<byte[], int> pezzo);
    }

    /// <summary>
    /// Windows Portable Devices: la stessa via di Esplora file, per Android (MTP) e iPhone (PTP), senza programmi aggiuntivi.
    /// Delle interfacce servono l'ordine dei metodi e le firme di quelli usati.
    /// </summary>
    sealed class Wpd : ITelefono
    {
        public const string Radice = "DEVICE";

        static readonly Guid Oggetto = new Guid("ef6b490d-5cd8-437a-affc-da8b60ee4a3c"), Programma = new Guid("204d9f0c-2292-4080-9f42-40664e70f859");
        static readonly Guid TipoCartella = new Guid("27e2e392-a111-48e0-ab0c-e17705a05f85"), TipoMemoria = new Guid("99ed0160-17ff-4c44-9d98-1d7a6f941921");
        static readonly Chiave[] Date = { new Chiave(Oggetto, 18), new Chiave(Oggetto, 19), new Chiave(Oggetto, 20) }; // creazione, modifica, scatto
        static Chiave Nome = new Chiave(Oggetto, 4), Tipo = new Chiave(Oggetto, 7), Peso = new Chiave(Oggetto, 11), NomeFile = new Chiave(Oggetto, 12);
        static Chiave Contenuto = new Chiave(new Guid("e81e79be-34f0-41bf-b53f-f1a06ae87842"), 0);

        readonly IPortableDevice dispositivo;
        readonly IPortableDeviceContent contenuto;
        readonly IPortableDeviceProperties proprieta;
        readonly IPortableDeviceResources risorse;
        readonly IPortableDeviceKeyCollection chiavi;

        public static List<Dispositivo> Elenco()
        {
            var m = (IPortableDeviceManager)new PortableDeviceManager();
            uint n = 0;
            m.GetDevices(null, ref n);
            var puntatori = new IntPtr[n];
            if (n > 0) m.GetDevices(puntatori, ref n);
            return puntatori.Take((int)n).Select(Testo).Where(id => id.IndexOf("wpdbusenum", StringComparison.OrdinalIgnoreCase) < 0) // chiavette USB
                .Select(id => new Dispositivo { Id = id, Nome = NomeDi(m, id) }).ToList();
        }

        static string NomeDi(IPortableDeviceManager m, string id)
        {
            var b = new StringBuilder(256);
            uint n = 256;
            if (m.GetDeviceFriendlyName(id, b, ref n) < 0 || b.ToString().Trim().Length == 0)
            {
                b.Clear();
                n = 256;
                m.GetDeviceDescription(id, b, ref n);
            }
            string nome = b.ToString().Trim();
            return nome.Length == 0 ? Testi.T("Telefono") : nome;
        }

        static string Testo(IntPtr p)
        {
            string s = Marshal.PtrToStringUni(p) ?? "";
            Marshal.FreeCoTaskMem(p);
            return s;
        }

        static IPortableDeviceValues Presentazione()
        {
            var v = (IPortableDeviceValues)new PortableDeviceValues();
            var k = new Chiave(Programma, 2);
            v.SetStringValue(ref k, "Media Online Extractor");
            k.Numero = 3; v.SetUnsignedIntegerValue(ref k, 2);
            k.Numero = 4; v.SetUnsignedIntegerValue(ref k, 0);
            k.Numero = 5; v.SetUnsignedIntegerValue(ref k, 0);
            k.Numero = 8; v.SetUnsignedIntegerValue(ref k, 0x20000); // SECURITY_IMPERSONATION
            k.Numero = 9; v.SetUnsignedIntegerValue(ref k, 0x80000000); // GENERIC_READ: sola lettura
            return v;
        }

        public Wpd(string id)
        {
            dispositivo = (IPortableDevice)new PortableDeviceFTM();
            dispositivo.Open(id, Presentazione());
            dispositivo.Content(out contenuto);
            contenuto.Properties(out proprieta);
            contenuto.Transfer(out risorse);
            chiavi = (IPortableDeviceKeyCollection)new PortableDeviceKeyCollection();
            foreach (var c in Date.Concat(new[] { Nome, Tipo, Peso, NomeFile })) { var k = c; chiavi.Add(ref k); }
        }

        public void Dispose()
        {
            try { dispositivo.Close(); } catch (Exception) { } // già scollegato
        }

        public List<Voce> Figli(string id)
        {
            var figli = new List<Voce>();
            IEnumPortableDeviceObjectIDs e;
            contenuto.EnumObjects(0, id, null, out e);
            try
            {
                var puntatori = new IntPtr[100];
                while (true)
                {
                    uint n;
                    int esito = e.Next((uint)puntatori.Length, puntatori, out n);
                    Marshal.ThrowExceptionForHR(esito);
                    figli.AddRange(puntatori.Take((int)n).Select(Testo).ToList().Select(Descrivi));
                    if (n == 0 || esito != 0) return figli; // S_FALSE: erano gli ultimi
                }
            }
            finally { Marshal.ReleaseComObject(e); }
        }

        // shortcut: una richiesta per file, circa un minuto con decine di migliaia di foto; se non basta, IPortableDevicePropertiesBulk
        Voce Descrivi(string id)
        {
            var r = new Voce { Id = id };
            try
            {
                IPortableDeviceValues v;
                proprieta.GetValues(id, chiavi, out v);
                try
                {
                    Guid tipo;
                    ulong peso;
                    v.GetGuidValue(ref Tipo, out tipo);
                    r.Cartella = tipo == TipoCartella || tipo == TipoMemoria;
                    if (v.GetStringValue(ref NomeFile, out r.Nome) != 0 || string.IsNullOrEmpty(r.Nome)) v.GetStringValue(ref Nome, out r.Nome);
                    if (string.IsNullOrEmpty(r.Nome)) r.Errore = "nome";
                    if (v.GetUnsignedLargeIntegerValue(ref Peso, out peso) == 0) r.Peso = (long)Math.Min(peso, long.MaxValue);
                    r.Data = Date.Select(k => LeggiData(v, k)).Where(d => d != null).Min(); // copiando da un telefono all'altro alcune diventano quelle della copia
                }
                finally { Marshal.ReleaseComObject(v); }
            }
            catch (Exception ex) { r.Errore = ex.Message; }
            return r;
        }

        static DateTime? LeggiData(IPortableDeviceValues v, Chiave k)
        {
            Variante p;
            if (v.GetValue(ref k, out p) != 0) return null;
            try
            {
                if (p.Tipo != 7) return null; // VT_DATE
                var d = DateTime.FromOADate(p.Data);
                return d.Year < 1990 ? (DateTime?)null : d; // orologio mai regolato
            }
            catch (ArgumentException) { return null; }
            finally { PropVariantClear(ref p); }
        }

        public void Leggi(string id, Action<byte[], int> pezzo)
        {
            uint ottimale = 0;
            IStream s;
            risorse.GetStream(id, ref Contenuto, 0, ref ottimale, out s);
            bool finito = false;
            var letti = Marshal.AllocCoTaskMem(4);
            try
            {
                var b = new byte[Math.Min(Math.Max(ottimale, 1 << 18), 1 << 22)];
                while (true)
                {
                    Marshal.WriteInt32(letti, 0);
                    s.Read(b, b.Length, letti);
                    int n = Marshal.ReadInt32(letti);
                    if (n == 0) { finito = true; return; }
                    pezzo(b, n);
                }
            }
            finally
            {
                if (!finito) try { risorse.Cancel(); } catch (Exception) { } // altrimenti il telefono continua a inviare
                Marshal.ReleaseComObject(s);
                Marshal.FreeCoTaskMem(letti);
            }
        }

        [DllImport("ole32.dll")] static extern int PropVariantClear(ref Variante v);

        [StructLayout(LayoutKind.Sequential, Pack = 4)]
        internal struct Chiave
        {
            public Guid Gruppo;
            public uint Numero;
            public Chiave(Guid gruppo, uint numero) { Gruppo = gruppo; Numero = numero; }
        }

        [StructLayout(LayoutKind.Explicit, Size = 24)]
        internal struct Variante
        {
            [FieldOffset(0)] public ushort Tipo;
            [FieldOffset(8)] public double Data;
        }

        [ComImport, Guid("0af10cec-2ecd-4b92-9581-34f6ae0637f3")] class PortableDeviceManager { }
        [ComImport, Guid("f7c0039a-4762-488a-b4b3-760ef9a1ba9b")] class PortableDeviceFTM { }
        [ComImport, Guid("0c15d503-d017-47ce-9016-7b3f978721cc")] class PortableDeviceValues { }
        [ComImport, Guid("de2d022d-2480-43be-97f0-d1fa2cf98f4f")] class PortableDeviceKeyCollection { }

        [ComImport, Guid("a1567595-4c2f-4574-a6fa-ecef917b9a40"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IPortableDeviceManager
        {
            void GetDevices([In, Out, MarshalAs(UnmanagedType.LPArray)] IntPtr[] id, ref uint quanti);
            void RefreshDeviceList();
            [PreserveSig] int GetDeviceFriendlyName([MarshalAs(UnmanagedType.LPWStr)] string id, [Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder nome, ref uint lungo);
            [PreserveSig] int GetDeviceDescription([MarshalAs(UnmanagedType.LPWStr)] string id, [Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder nome, ref uint lungo);
        }

        [ComImport, Guid("625e2df8-6392-4cf0-9ad1-3cfa5f17775c"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IPortableDevice
        {
            void Open([MarshalAs(UnmanagedType.LPWStr)] string id, IPortableDeviceValues programma);
            void SendCommand();
            void Content(out IPortableDeviceContent contenuto);
            void Capabilities();
            void Cancel();
            void Close();
        }

        [ComImport, Guid("6a96ed84-7c73-4480-9938-bf5af477d426"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IPortableDeviceContent
        {
            void EnumObjects(uint opzioni, [MarshalAs(UnmanagedType.LPWStr)] string padre, IPortableDeviceValues filtro, out IEnumPortableDeviceObjectIDs elenco);
            void Properties(out IPortableDeviceProperties proprieta);
            void Transfer(out IPortableDeviceResources risorse);
        }

        [ComImport, Guid("10ece955-cf41-4728-bfa0-41eedf1bbf19"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IEnumPortableDeviceObjectIDs
        {
            [PreserveSig] int Next(uint quanti, [Out, MarshalAs(UnmanagedType.LPArray, SizeParamIndex = 0)] IntPtr[] id, out uint letti);
        }

        [ComImport, Guid("7f6d695c-03df-4439-a809-59266beee3a6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IPortableDeviceProperties
        {
            void GetSupportedProperties();
            void GetPropertyAttributes();
            void GetValues([MarshalAs(UnmanagedType.LPWStr)] string id, IPortableDeviceKeyCollection chiavi, out IPortableDeviceValues valori);
        }

        [ComImport, Guid("fd8878ac-d841-4d17-891c-e6829cdb6934"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IPortableDeviceResources
        {
            void GetSupportedResources();
            void GetResourceAttributes();
            void GetStream([MarshalAs(UnmanagedType.LPWStr)] string id, ref Chiave chiave, uint modo, ref uint ottimale, out IStream dati);
            void Delete();
            void Cancel();
        }

        [ComImport, Guid("dada2357-e0ad-492e-98db-dd61c53ba353"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IPortableDeviceKeyCollection
        {
            void GetCount();
            void GetAt();
            void Add(ref Chiave chiave);
        }

        [ComImport, Guid("6848f6f2-3155-4f86-b6f5-263eeeab3143"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
        interface IPortableDeviceValues
        {
            void GetCount();
            void GetAt();
            void SetValue();
            [PreserveSig] int GetValue(ref Chiave k, out Variante v);
            void SetStringValue(ref Chiave k, [MarshalAs(UnmanagedType.LPWStr)] string v);
            [PreserveSig] int GetStringValue(ref Chiave k, [MarshalAs(UnmanagedType.LPWStr)] out string v);
            void SetUnsignedIntegerValue(ref Chiave k, uint v);
            [PreserveSig] int GetUnsignedIntegerValue(ref Chiave k, out uint v);
            void SetSignedIntegerValue();
            void GetSignedIntegerValue();
            void SetUnsignedLargeIntegerValue(ref Chiave k, ulong v);
            [PreserveSig] int GetUnsignedLargeIntegerValue(ref Chiave k, out ulong v);
            void SetSignedLargeIntegerValue();
            void GetSignedLargeIntegerValue();
            void SetFloatValue();
            void GetFloatValue();
            void SetErrorValue();
            void GetErrorValue();
            void SetKeyValue();
            void GetKeyValue();
            void SetBoolValue();
            void GetBoolValue();
            void SetIUnknownValue();
            void GetIUnknownValue();
            void SetGuidValue(ref Chiave k, ref Guid v);
            [PreserveSig] int GetGuidValue(ref Chiave k, out Guid v);
        }
    }

#if PROVA
    /// <summary>Telefoni finti: ogni sottocartella di FINTO_TELEFONO è un telefono e contiene le sue memorie.</summary>
    sealed class Finto : ITelefono
    {
        public static readonly string Cartella = Environment.GetEnvironmentVariable("FINTO_TELEFONO");
        readonly string radice;

        static bool Collegato(string radice) { return Directory.Exists(radice) && !File.Exists(radice + ".scollegato"); }

        public static List<Dispositivo> Elenco()
        {
            return Directory.GetDirectories(Cartella).Where(Collegato)
                .Select(c => new Dispositivo { Id = Path.GetFileName(c) + (c.Contains("iPhone") ? "|vid_05ac" : ""), Nome = Path.GetFileName(c) }).ToList();
        }

        public Finto(string id) { radice = Path.Combine(Cartella, id.Split('|')[0]); Verifica(); }
        void Verifica() { if (!Collegato(radice)) throw new COMException("scollegato", unchecked((int)0x8007048F)); }
        public void Dispose() { }

        public List<Voce> Figli(string id)
        {
            Verifica();
            return new DirectoryInfo(id == Wpd.Radice ? radice : id).GetFileSystemInfos().Select(f => new Voce
            {
                Id = f.FullName, Nome = f.Name, Cartella = f is DirectoryInfo, Peso = f is FileInfo ? ((FileInfo)f).Length : 0, Data = f.LastWriteTime,
                Errore = f.Name.StartsWith("illeggibile") ? "finto" : null
            }).ToList();
        }

        public void Leggi(string id, Action<byte[], int> pezzo)
        {
            var b = File.ReadAllBytes(id);
            int fine = id.Contains("incompleto") ? b.Length / 2 : b.Length;
            for (int i = 0; i < fine; i += 4096)
            {
                if (id.Contains("lento")) Thread.Sleep(200);
                Verifica();
                pezzo(b.Skip(i).Take(4096).ToArray(), Math.Min(4096, fine - i));
            }
        }
    }
#endif
}
