using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Threading;

namespace MediaOnlineExtractor
{
    public enum Servizio { ICloud, Google, Telefono }

    public enum Passo { Accesso, Codice, Esportazione, Riepilogo, Download }

    public enum Esito { Attivo, InFermata, Fermo, Incompleto, Finito }

    /// <summary>
    /// Un account iCloud (motore icloudpd) o Google (esportazione di Takeout), oppure un telefono, con la sua cartella. Non conosce la finestra:
    /// espone solo lo stato da mostrare e segnala i cambiamenti con Cambiato. Vive sul thread della finestra.
    /// </summary>
    public sealed class Account : INotifyPropertyChanged
    {
        static readonly Regex RxTotale = new Regex(@"Downloading (\d+|the first) \S+ (?:photo|video)");
        static readonly Regex RxTelefono = new Regex(@"^\s+([a-z0-9]): (.+)$");
        static readonly Regex RxSalvato = new Regex(@" INFO\s+Downloaded (.+)$");
        static readonly Regex RxDifferenza = new Regex(@"iCloud counts (\d+) items in .+? but listed (\d+)");
        static readonly Regex RxFallito = new Regex(
            "retried on the next run|resumed on the next run|downloaded again on the next run|" +
            "Could not find URL to download|Could not connect to iCloud to download|" +
            "Connection lost while downloading|IOError while writing file|" +
            "Could not download .* Please try again later|size does not exist for|Could not create folder");

        readonly Dispatcher dispatcher;
        readonly AreaTemporanea area;
        readonly Func<Account, IEnumerable<Account>> altri;
        readonly DispatcherTimer timer = new DispatcherTimer();
        readonly List<string> registro = new List<string>();
        readonly List<KeyValuePair<string, string>> telefoniLetti = new List<KeyValuePair<string, string>>();

        Motore motore;
        Importatore letto, importatore; // l'elenco pronto da importare; l'importazione in corso
        Task importazione;
        bool perDownload, codiceErrato, interrotto, lettura, chiuso;
        enum Elenco { No, Librerie, Album }
        Elenco elenco; // che cosa si sta elencando, al posto dei conteggi
        readonly List<string> elencati = new List<string>();
        // un passaggio del motore ha una fase per ogni fonte scelta; "prima" conta gli elementi di quelle già finite
        int fase, prima, totaleFase;
        bool riprendi; // da continuare appena l'account è pronto
        readonly HashSet<string> gestiti = new HashSet<string>(); // esportazioni già importate da sole
        string spazioAccettato;
        bool dimenticato; // chiuso senza conservare la sessione
        string statoPrecedente = "", ultimoErrore = "";
        int inviiPassword, nonElencati;
        DateTime scadenzaVideo;

        /// <summary>Da 1 in su: decide l'indirizzo locale del motore (127.0.0.Numero).</summary>
        public readonly int Numero;

        // ---- stato mostrato dalla finestra ----
        public Passo Passo;
        public Servizio Servizio;
        /// <summary>L'utente ha scelto il servizio a mano: l'indirizzo non lo cambia più.</summary>
        public bool ServizioScelto;
        public bool Ricorda;
        /// <summary>L'email con cui l'accesso è riuscito; null se non è mai riuscito.</summary>
        public string EmailCollegata;
        // accesso
        public string Email = "", Password = "", AttesaAccesso, ErroreAccesso;
        public bool DettagliAccesso;
        // codice
        public string Codice = "", IstruzioniCodice = "", ErroreCodice, AttesaCodice, SmsScelto;
        public bool SoloScelta;
        public List<KeyValuePair<string, string>> Telefoni = new List<KeyValuePair<string, string>>();
        // esportazione di Google
        public List<string> Zip = new List<string>();
        public bool ZipScelti;
        public string ErroreEsportazione;
        // telefono
        /// <summary>Il telefono di questa riga; null finché non ne è stato scelto uno.</summary>
        public string IdTelefono;
        public string StatoTelefono;
        /// <summary>Telefoni pronti che nessun'altra riga usa.</summary>
        public List<Dispositivo> TelefoniLiberi = new List<Dispositivo>();
        // riepilogo
        public string NotaRiepilogo;
        public int Totale = -1, Video = -1;
        public bool ConteggiChiusi, InAvvio;
        /// <summary>Ogni quanti minuti cercare foto nuove; 0 mai.</summary>
        public int Minuti;
        public Scelte Scelte = new Scelte();
        /// <summary>L'account usa la Protezione avanzata dei dati: il consenso si dà su un dispositivo Apple.</summary>
        public bool Adp;
        /// <summary>Null finché non sono stati letti.</summary>
        public List<string> Librerie, Album;
        public bool LetturaElenchi { get { return elenco != Elenco.No; } }
        public string ErroreElenchi;
        public string Destinazione = "", ErroreRiepilogo;
        // download
        public Esito Esito;
        public string Titolo = "", Nota, FileCorrente = "", Cartella = "";
        public int Contati, DaContare, Salvati, Falliti;
        public bool Completato, DettagliDownload;

        public event Action<Account> Cambiato;
        public event PropertyChangedEventHandler PropertyChanged;

        public Account(int numero, Dispatcher d, AreaTemporanea a, Func<Account, IEnumerable<Account>> altriAccount)
        {
            Numero = numero;
            dispatcher = d;
            area = a;
            altri = altriAccount;
            timer.Interval = TimeSpan.FromMilliseconds(500);
            timer.Tick += async delegate { await Controlla(); };
        }

        void Avvisa()
        {
            if (chiuso) return;
            if (PropertyChanged != null) PropertyChanged(this, new PropertyChangedEventArgs(null));
            if (Cambiato != null) Cambiato(this);
        }

        // ---- riga nell'elenco degli account ----

        /// <summary>Aggiorna solo il nome nell'elenco mentre si scrive.</summary>
        public void ScriviEmail(string testo)
        {
            Email = testo;
            if (!ServizioScelto) Servizio = Riconosci(testo);
            if (PropertyChanged != null) PropertyChanged(this, new PropertyChangedEventArgs(null));
        }

        /// <summary>
        /// Dall'indirizzo si riconosce solo Gmail. Un account Apple può avere qualunque indirizzo, anche Gmail,
        /// e un dominio aziendale può essere di Google: per questo la scelta resta modificabile.
        /// </summary>
        public static Servizio Riconosci(string email)
        {
            return Regex.IsMatch(email.Trim(), @"@(gmail|googlemail)\.com$", RegexOptions.IgnoreCase) ? Servizio.Google : Servizio.ICloud;
        }

        public bool Google { get { return Servizio == Servizio.Google; } }
        public bool DaTelefono { get { return Servizio == Servizio.Telefono; } }
        /// <summary>Foto già su questo computer o collegate a lui: niente motore, filtri e controlli periodici.</summary>
        public bool DaImportare { get { return Servizio != Servizio.ICloud; } }

        /// <summary>Null se l'account non va conservato.</summary>
        public Ricordo DaRicordare
        {
            get
            {
                if (!Ricorda || EmailCollegata == null) return null;
                bool daRiprendere = riprendi || (Passo == Passo.Download && (Esito == Esito.Attivo || (Esito == Esito.Fermo && !interrottoDaUtente)));
                return new Ricordo
                {
                    Numero = Numero, Email = EmailCollegata, Servizio = Servizio, Destinazione = Destinazione, Minuti = Minuti,
                    Scelte = Scelte, Adp = Adp, Riprendi = daRiprendere, Zip = daRiprendere && Google ? Zip : null, IdTelefono = IdTelefono
                };
            }
        }

        public void Carica(Ricordo r)
        {
            Email = EmailCollegata = r.Email;
            Servizio = r.Servizio;
            ServizioScelto = Ricorda = true;
            Destinazione = r.Destinazione ?? "";
            Minuti = r.Minuti;
            Scelte = r.Scelte ?? new Scelte();
            if (Scelte.Fonti == null || Scelte.Fonti.Count == 0) Scelte.Fonti = new List<string> { "" };
            Adp = r.Adp;
            riprendi = r.Riprendi;
            IdTelefono = r.IdTelefono;
            if (!DaImportare) return;
            Passo = Passo.Esportazione;
            if (!riprendi || r.Zip == null) return;
            Zip = r.Zip;
            ZipScelti = true;
        }

        /// <summary>Alla riapertura: ricollega l'account e continua il download che era in corso.</summary>
        public async Task Inizia()
        {
            if (DaTelefono) return; // ci pensa TelefoniTrovati, appena è collegato
            if (!Google) { await Accedi(); return; }
            if (!riprendi || Zip.Count == 0) { riprendi = false; return; }
            await UsaZip();
            await Continua();
        }

        async Task Continua()
        {
            if (!riprendi || !Pronto) return;
            riprendi = false;
            await Scarica();
        }

        /// <summary>Quello che merita un avviso quando la finestra è nascosta; null se non c'è nulla di nuovo da dire.</summary>
        public string Notizia
        {
            get
            {
                if (ServeAttenzione) return Riassunto;
                return Passo == Passo.Download && Completato ? T("Completato. File salvati: ") + N(Salvati) : null;
            }
        }

        public string Nome { get { return Email.Trim().Length > 0 ? Email.Trim() : DaTelefono ? T("Telefono") : T("Nuovo account"); } }

        public string RigaElenco { get { return (Email.Trim().Length == 0 ? "" : Google ? "Google · " : DaTelefono ? T("Telefono · ") : "iCloud · ") + Riassunto; } }

        public string Riassunto
        {
            get
            {
                switch (Passo)
                {
                    case Passo.Accesso:
                        return AttesaAccesso != null ? T("Accesso in corso") : ErroreAccesso != null ? T("Accesso non riuscito") : T("Da collegare");
                    case Passo.Codice:
                        return AttesaCodice != null ? T("Verifica del codice") : T("Serve il codice");
                    case Passo.Esportazione:
                        if (DaTelefono) return ErroreEsportazione != null ? T("Telefono non leggibile") : T("In attesa del telefono");
                        return ErroreEsportazione != null ? T("File non leggibili") : Zip.Count > 0 ? T("File trovati: ") + N(Zip.Count) : T("In attesa dei file");
                    case Passo.Riepilogo:
                        return Totale < 0 ? T("Conto foto e video") : Totale == 0 ? T("Nessuna foto") : T("Pronto: ") + N(Totale) + T(" elementi");
                    default:
                        if (Esito == Esito.Finito) return T("Completato");
                        if (Esito == Esito.Incompleto) return T("File mancanti: ") + N(Falliti);
                        if (Esito == Esito.Fermo) return T("Fermo al ") + Percento + "%";
                        if (Completato && Falliti == 0) return T("Completato, continuo a controllare");
                        return Contati == 0 ? T("Preparo il download") : Percento + "%, " + N(Contati) + T(" di ") + N(DaContare);
                }
            }
        }

        public bool ServeAttenzione
        {
            get
            {
                return (Passo == Passo.Codice && AttesaCodice == null) || (Passo == Passo.Accesso && ErroreAccesso != null) ||
                    (Passo == Passo.Esportazione && Zip.Count > 0) || (Passo == Passo.Riepilogo && ErroreRiepilogo != null) ||
                    (Passo == Passo.Download && (Esito == Esito.Incompleto || (Esito == Esito.Fermo && !interrottoDaUtente)));
            }
        }
        bool interrottoDaUtente;

        public Visibility Pallino { get { return ServeAttenzione ? Visibility.Visible : Visibility.Hidden; } }
        public Visibility BarraVisibile { get { return Passo == Passo.Download ? Visibility.Visible : Visibility.Hidden; } }

        public int Percento
        {
            get
            {
                if (Completato && Falliti == 0) return 100;
                if (DaContare <= 0) return 0;
                return Math.Min(99, (int)(100L * Contati / DaContare)); // 100% solo a lavoro finito davvero
            }
        }

        public bool Scaricando { get { return Passo == Passo.Download && (Esito == Esito.Attivo || Esito == Esito.InFermata); } }
        public bool Pronto { get { return Passo == Passo.Riepilogo && Totale > 0 && !InAvvio; } }

        static string T(string testo) { return Testi.T(testo); }
        public static string N(int n) { return n.ToString("N0", Testi.Cultura); }

        // ------------------------------------------------------------ accesso

        public async Task Accedi()
        {
            if (AttesaAccesso != null) return;
            string e = Email.Trim();
            if (!Regex.IsMatch(e, @"^[^\s@]+@[^\s@]+$") || e.StartsWith("-")) { FallisciAccesso(T("Scrivi l'indirizzo email completo dell'account."), false); return; }
            if (altri(this).Any(a => a.Servizio == Servizio && string.Equals(a.Email.Trim(), e, StringComparison.OrdinalIgnoreCase) && (a.Passo != Passo.Accesso || a.AttesaAccesso != null)))
            {
                FallisciAccesso(T("Questo account è già nell'elenco."), false);
                return;
            }
            if (Google)
            {
                Email = EmailCollegata = e;
                ErroreAccesso = null;
                Passo = Passo.Esportazione;
                Avvisa();
                return;
            }
            // un account ricordato prova prima con la sessione salvata
            if (Password.Length == 0 && e != EmailCollegata) { FallisciAccesso(T("Scrivi la password dell'account Apple."), false); return; }
            Email = e;
            codiceErrato = false;
            registro.Clear();
            await Conta();
        }

        /// <summary>Accede e legge i conteggi in prova (--dry-run): non scarica nulla.</summary>
        async Task Conta()
        {
            Totale = Video = -1;
            ConteggiChiusi = false;
            elenco = Elenco.No;
            fase = 0;
            AttesaAccesso = T("Collegamento ad Apple in corso. Può servire fino a un minuto.");
            ErroreAccesso = null;
            Avvisa();
            string vuota = Path.Combine(area.Cartella(Numero), "conteggio");
            Directory.CreateDirectory(vuota);
            var a = ArgomentiComuni();
            foreach (var f in Scelte.TuttaLaLibreria ? new List<string> { "", Scelte.Album + "Videos" } : Scelte.Fonti)
            {
                a.AddRange(ArgomentiFonte(f));
                a.AddRange(new[] { "--directory", vuota, "--dry-run" });
            }
            await Avvia(false, a);
        }

        IEnumerable<string> ArgomentiFonte(string f)
        {
            yield return "--username";
            yield return Email;
            if (f.StartsWith(Scelte.Libreria)) yield return "--library=" + f.Substring(Scelte.Libreria.Length);
            if (f.StartsWith(Scelte.Album)) yield return "--album=" + f.Substring(Scelte.Album.Length);
        }

        /// <summary>Filtri e opzioni validi per tutte le fonti.</summary>
        IEnumerable<string> ArgomentiScelte()
        {
            if (Scelte.Tipo == Tipo.SoloFoto) yield return "--skip-videos";
            if (Scelte.Tipo == Tipo.SoloVideo) yield return "--skip-photos";
            if (Scelte.Dal != null) { yield return "--skip-created-before"; yield return Scelte.Dal; }
            // il limite di icloudpd è un istante: per comprendere l'ultimo giorno serve la mezzanotte dopo
            if (Scelte.Al != null) { yield return "--skip-created-after"; yield return DateTime.Parse(Scelte.Al, CultureInfo.InvariantCulture).AddDays(1).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture); }
            if (Scelte.Completa) yield return "--set-exif-datetime";
        }

        // ------------------------------------------------------------ librerie e album

        /// <summary>Chiede a iCloud le librerie condivise e gli album. Interrompe i conteggi, che Scegli rifà.</summary>
        public async Task LeggiElenchi()
        {
            if (DaImportare || LetturaElenchi || Album != null) return;
            ErroreElenchi = null;
            await Elenca(Elenco.Librerie);
        }

        async Task Elenca(Elenco quale)
        {
            elenco = quale;
            elencati.Clear();
            Avvisa();
            var a = ArgomentiComuni();
            a.AddRange(new[] { "--username", Email, quale == Elenco.Librerie ? "--list-libraries" : "--list-albums" });
            await Avvia(false, a);
        }

        async Task ElencoFinito(int codice)
        {
            if (codice != 0) { elenco = Elenco.No; ErroreElenchi = Spiega(ultimoErrore); Avvisa(); return; }
            if (elenco == Elenco.Librerie)
            {
                Librerie = elencati.Where(l => l.StartsWith("SharedSync-")).ToList();
                await Elenca(Elenco.Album);
                return;
            }
            Album = elencati.Where(l => l != "Recently Deleted").ToList();
            elenco = Elenco.No;
            Avvisa();
        }

        /// <summary>Applica le opzioni; con null lascia quelle di prima. Se serve, rifà i conteggi.</summary>
        public async Task Scegli(Scelte nuove)
        {
            bool riconta = !DaImportare && (!ConteggiChiusi || (nuove != null && !nuove.Fonti.SequenceEqual(Scelte.Fonti)));
            if (nuove != null) Scelte = nuove;
            ErroreRiepilogo = null;
            if (riconta) await Conta(); else Avvisa();
        }

        List<string> ArgomentiComuni()
        {
            var a = new List<string> {
                "--password-provider", "webui", "--mfa-provider", "console",
                "--webui-host", Motore.Indirizzo(Numero), "--webui-api",
                "--log-level", "info", "--no-progress-bar",
                "--folder-structure", "{:%Y/%m}", // Anno\Mese, senza cartelle per giorno
                "--cookie-directory", area.Sessione(Numero) };
            if (Adp) a.Add("--adp-web-access");
            return a;
        }

        void FallisciAccesso(string testo, bool dettagli)
        {
            Passo = Passo.Accesso;
            elenco = Elenco.No;
            AttesaAccesso = AttesaCodice = null;
            ErroreAccesso = testo;
            DettagliAccesso = dettagli;
            Avvisa();
        }

        /// <summary>Interrompe l'accesso e torna a email e password.</summary>
        public async Task TornaAllAccesso()
        {
            await ChiudiMotore(false);
            if (EmailCollegata == null) await Task.Run(delegate { area.NuovaSessione(Numero); });
            Password = Codice = "";
            codiceErrato = riprendi = false;
            elenco = Elenco.No;
            ErroreCodice = null;
            Passo = Passo.Accesso;
            AttesaAccesso = AttesaCodice = ErroreAccesso = null;
            Avvisa();
        }

        // ------------------------------------------------------------ codice 2FA

        void ChiediCodice(string domanda)
        {
            Passo = Passo.Codice;
            AttesaCodice = AttesaAccesso = null;
            Codice = "";
            // "Please choose an option" appartiene alla vecchia verifica in due passaggi: prima si sceglie dove riceverlo
            SoloScelta = domanda.StartsWith("Please choose");
            if (domanda.Contains("over SMS")) IstruzioniCodice = T("Scrivi il codice di 6 cifre arrivato via SMS al numero ") + SmsScelto + ".";
            else if (SoloScelta) IstruzioniCodice = T("Scegli qui sotto dove ricevere il codice.");
            else IstruzioniCodice = T("Un avviso è arrivato su iPhone, iPad o Mac: tocca Consenti e scrivi qui le 6 cifre.");
            Telefoni = domanda.Contains("device index") || SoloScelta
                ? telefoniLetti.Select(t => new KeyValuePair<string, string>(t.Key, t.Value.Replace("SMS to ", ""))).ToList()
                : new List<KeyValuePair<string, string>>();
            telefoniLetti.Clear();
            ErroreCodice = codiceErrato ? T("Codice non corretto. Apple ne ha inviato uno nuovo: usa l'ultimo arrivato.") : null;
            codiceErrato = false;
            Avvisa();
        }

        public void InviaCodice()
        {
            if (Passo != Passo.Codice || AttesaCodice != null || SoloScelta) return;
            ErroreCodice = Codice.Length == 6 ? null : T("Il codice è di 6 cifre.");
            if (ErroreCodice == null)
            {
                AttesaCodice = T("Verifica del codice in corso…");
                if (motore != null) motore.Rispondi(Codice);
            }
            Avvisa();
        }

        public void InviaSms(KeyValuePair<string, string> telefono)
        {
            SmsScelto = telefono.Value;
            ErroreCodice = null;
            AttesaCodice = T("Invio dell'SMS in corso…");
            if (motore != null) motore.Rispondi(telefono.Key);
            Avvisa();
        }

        // ------------------------------------------------------------ riepilogo

        void VaiAlRiepilogo()
        {
            AttesaAccesso = NotaRiepilogo = null;
            if (Passo != Passo.Riepilogo)
            {
                Passo = Passo.Riepilogo;
                EmailCollegata = Email;
                Password = ""; // da qui basta la sessione
                AttesaAccesso = AttesaCodice = ErroreRiepilogo = null;
                if (Destinazione.Length == 0) Destinazione = CartellaProposta();
            }
            Avvisa();
        }

        string CartellaProposta()
        {
            string radice = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), Google ? T("Foto Google") : DaTelefono ? T("Foto dal telefono") : T("Foto iCloud"));
            if (DaTelefono) // due iPhone hanno lo stesso nome
                return Enumerable.Range(1, 99).Select(n => Path.Combine(radice, Importatore.Pulisci(Email) + (n == 1 ? "" : " (" + n + ")"))).First(CartellaLibera);
            string breve = Path.Combine(radice, Regex.Replace(Email.Split('@')[0], "[^A-Za-z0-9._-]", "_").TrimEnd('.'));
            if (CartellaLibera(breve)) return breve;
            return Path.Combine(radice, Regex.Replace(Email, "[^A-Za-z0-9._@-]", "_").TrimEnd('.')); // mario@example.com e mario@example.org
        }

        /// <summary>Le foto di account diversi non devono mai finire nella stessa cartella.</summary>
        bool CartellaLibera(string p)
        {
            string mia = Normale(p);
            return !altri(this).Any(a => Normale(a.Passo == Passo.Download ? a.Cartella : a.Destinazione) == mia);
        }

        static string Normale(string p)
        {
            try { return Path.GetFullPath(p.Trim()).TrimEnd('\\').ToUpperInvariant(); }
            catch (Exception) { return p.Trim().ToUpperInvariant(); }
        }

        public void CambiaCartella()
        {
            Passo = Passo.Riepilogo;
            ErroreRiepilogo = null;
            Avvisa();
        }

        static string ProvaCartella(string p)
        {
            try
            {
                if (!Path.IsPathRooted(p) || p.StartsWith("-")) return T("Scegli una cartella con Sfoglia.");
                Directory.CreateDirectory(p);
                string prova = Path.Combine(p, ".prova-" + Guid.NewGuid().ToString("N"));
                using (new FileStream(prova, FileMode.CreateNew, FileAccess.Write, FileShare.None, 1, FileOptions.DeleteOnClose)) { }
                return null;
            }
            catch (Exception) { return T("Non riesco a scrivere in questa cartella. Scegline un'altra."); }
        }

        // ------------------------------------------------------------ esportazione di Google

        /// <summary>Cerca le esportazioni già scaricate. Con più account Google non si sa di chi sono: le sceglie l'utente.</summary>
        public async Task CercaZip()
        {
            bool finito = Google && Scelte.Automatico && Passo == Passo.Download && Esito == Esito.Finito;
            if (!finito && (Passo != Passo.Esportazione || ZipScelti)) return;
            var trovati = altri(this).Any(a => a.Google) ? new List<string>() : await Task.Run(delegate { return Takeout.Cerca(); });
            var nuovi = trovati.Where(z => !gestiti.Contains(Firma(z))).ToList();
            bool importa = Scelte.Automatico && nuovi.Count > 0 && await Task.Run(delegate { return Takeout.Ferme(nuovi); });
            if (chiuso || (finito ? Passo != Passo.Download || Esito != Esito.Finito : Passo != Passo.Esportazione || ZipScelti)) return;
            if (importa)
            {
                foreach (var z in nuovi) gestiti.Add(Firma(z));
                CambiaZip();
                Zip = nuovi;
                await UsaZip();
                if (Pronto) await Scarica();
                return;
            }
            if (finito || trovati.SequenceEqual(Zip)) return;
            Zip = trovati;
            ErroreEsportazione = null;
            Avvisa();
        }

        static string Firma(string file)
        {
            var f = new FileInfo(file);
            return file + "|" + (f.Exists ? f.Length + "|" + f.LastWriteTimeUtc.Ticks : "");
        }

        public void ScegliZip(IEnumerable<string> file)
        {
            Zip = file.OrderBy(f => f, StringComparer.OrdinalIgnoreCase).ToList();
            ZipScelti = true;
            ErroreEsportazione = null;
            Avvisa();
        }

        /// <summary>Torna alla scelta dei file o del telefono, anche per importare di nuovo.</summary>
        public void CambiaZip()
        {
            Zip = new List<string>();
            ZipScelti = false;
            TelefoniLiberi = new List<Dispositivo>();
            StatoTelefono = ErroreEsportazione = null;
            if (letto != null) letto.Annulla();
            letto = null;
            Passo = Passo.Esportazione;
            Avvisa();
        }

        /// <summary>Legge gli zip e conta foto e video, senza estrarre nulla.</summary>
        public async Task UsaZip()
        {
            if (Passo != Passo.Esportazione || Zip.Count == 0) return;
            await Leggi(new Takeout(Zip), T("In questi file non ci sono foto o video di Google Foto."));
        }

        /// <summary>Conta foto e video, senza copiare nulla.</summary>
        async Task Leggi(Importatore t, string vuoto)
        {
            letto = t;
            Totale = Video = -1;
            ConteggiChiusi = false;
            VaiAlRiepilogo();
            if (DaTelefono) NotaRiepilogo = T("Con molte foto può servire qualche minuto. Tieni il telefono sbloccato.");
            Avvisa();
            string errore = null;
            var cronometro = Stopwatch.StartNew();
            try { await Task.Run(new Action(t.Conta)); Annota("elenco: " + t.Totale + " in " + cronometro.ElapsedMilliseconds + " ms" + t.Dettagli); }
            catch (Exception ex) { foreach (var e in t.Errori) Annota(e); Annota(ex.ToString()); errore = ex.Message; }
            if (chiuso || letto != t) return;
            if (errore == null && t.Totale == 0) errore = vuoto;
            if (errore != null)
            {
                letto = null;
                Passo = Passo.Esportazione;
                ErroreEsportazione = errore;
                Avvisa();
                return;
            }
            Totale = t.Totale;
            Video = t.Video;
            byteDaCopiare = t.Byte;
            ConteggiChiusi = true;
            NotaRiepilogo = t.Avvertenza;
            Avvisa();
        }

        // ------------------------------------------------------------ telefono

        /// <summary>Apre la pagina che aspetta il telefono.</summary>
        public void AspettaTelefono()
        {
            Servizio = Servizio.Telefono;
            ServizioScelto = true;
            CambiaZip();
        }

        /// <summary>Telefoni collegati in questo momento. Se ce n'è uno solo, o è quello di questa riga, lo legge subito.</summary>
        public async Task TelefoniTrovati(List<Dispositivo> tutti, string problema)
        {
            if (!DaTelefono || Passo != Passo.Esportazione) return;
            var miei = tutti.Where(d => !altri(this).Any(a => a.DaTelefono && a.IdTelefono == d.Id)).ToList();
            var liberi = miei.Where(d => d.Leggibile).ToList();
            string stato = problema ?? (tutti.Count == 0 ? T("Nessun telefono, per ora.")
                : miei.Count == 0 ? T("Già nell'elenco: ") + string.Join(", ", tutti.Select(d => d.Nome))
                : liberi.Count == 0 ? T("Trovato: ") + miei[0].Nome + T(". Sbloccalo e consenti l'accesso alle foto.")
                : T("Scegli quale importare:"));
            if (stato != StatoTelefono || !liberi.Select(d => d.Id).SequenceEqual(TelefoniLiberi.Select(d => d.Id)))
            {
                StatoTelefono = stato;
                TelefoniLiberi = liberi;
                ErroreEsportazione = null; // qualcosa è cambiato: vale la pena riprovare
                Avvisa();
            }
            var d1 = IdTelefono != null ? liberi.FirstOrDefault(d => d.Id == IdTelefono) : liberi.Count == 1 ? liberi[0] : null;
            if (d1 != null && ErroreEsportazione == null) await UsaTelefono(d1);
        }

        public async Task UsaTelefono(Dispositivo d)
        {
            if (Passo != Passo.Esportazione) return;
            if (d.Nome != Email) Destinazione = "";
            IdTelefono = d.Id;
            Email = d.Nome;
            ErroreEsportazione = null;
            await Leggi(new Telefono(d.Id), T("Su questo telefono non vedo foto o video. Sbloccalo, consenti l'accesso e riprova."));
            await Continua();
        }

        long byteDaCopiare;

        async Task Importa(string p)
        {
            interrotto = false;
            Titolo = DaTelefono ? T("Copio le foto…") : T("Ordino le foto…");
            bool completa = Scelte.Completa;
            // un telefono appena letto non va riletto
            var t = importatore = !DaTelefono ? new Takeout(Zip) : letto ?? new Telefono(IdTelefono);
            letto = null;
            importazione = Task.Run(delegate { t.Importa(p, completa); });
            timer.Start();
            string errore = null;
            try { await importazione; }
            catch (Exception ex) { Annota(ex.ToString()); errore = ex.Message; }
            foreach (var e in t.Errori) Annota(e);
            LeggiImportazione(t);
            if (t != importatore) return; // fermata: lo stato lo scrive chi l'ha fermata
            importatore = null;
            timer.Stop();
            if (t.DiscoPieno) { Fermato(T("Spazio esaurito"), T("Il disco è pieno. Libera spazio e premi Riprendi, oppure scegli una cartella su un altro disco."), true); return; }
            if (errore != null) { Fermato(T("Importazione interrotta"), errore, true); return; }
            Fine();
            Nota = Falliti > 0 ? Nota + t.SeMancano : t.Conclusione();
            Avvisa();
        }

        void LeggiImportazione(Importatore t)
        {
            if (t.Totale > 0) DaContare = t.Totale;
            Contati = t.Fatti;
            Salvati = t.Salvati;
            Falliti = t.Falliti;
            FileCorrente = t.FileCorrente;
        }

        /// <summary>Avviso se lo spazio sembra poco; null se basta o non si sa. Per iCloud, che non dice quanto pesano i file, è una stima.</summary>
        string ProvaSpazio(string p)
        {
            try
            {
                long libero = new DriveInfo(Path.GetPathRoot(Path.GetFullPath(p))).AvailableFreeSpace;
#if PROVA
                libero = long.Parse(Environment.GetEnvironmentVariable("FINTO_SPAZIO") ?? libero.ToString());
#endif
                int video = Math.Max(0, Video);
                long serve = DaImportare ? byteDaCopiare
                    : 3000000L * (Scelte.Tipo == Tipo.SoloVideo ? 0 : Totale - video) + 50000000L * (Scelte.Tipo == Tipo.SoloFoto ? 0 : video);
                if (serve <= libero) return null;
                serve -= new DirectoryInfo(p).EnumerateFiles("*", SearchOption.AllDirectories).Sum(f => f.Length); // già scaricati
                if (serve <= libero) return null;
                return T("Lo spazio potrebbe non bastare: servono circa ") + Giga(serve) + T(" e sono liberi ") + Giga(libero) +
                    T(". Scegli un altro disco, oppure premi di nuovo per continuare lo stesso.");
            }
            catch (Exception) { return null; } // dischi di rete o cartelle protette: se ne accorge il download
        }

        static string Giga(long b) { return (b / 1e9).ToString("N1", Testi.Cultura) + " GB"; }

        // ------------------------------------------------------------ download

        public async Task Scarica()
        {
            if (InAvvio) return;
            InAvvio = true;
            Avvisa();
            string p = Destinazione.Trim();
            string errore = p.Length > 0 && !CartellaLibera(p) ? T("Un altro account usa già questa cartella. Scegline una diversa.") : null;
            if (errore == null) errore = await Task.Run(delegate { return ProvaCartella(p); });
            if (errore == null && spazioAccettato != p)
            {
                errore = await Task.Run(delegate { return ProvaSpazio(p); });
                if (errore != null) spazioAccettato = p; // l'utente lo sa: la prossima volta si parte
            }
            InAvvio = false;
            if (chiuso) return;
            if (errore != null)
            {
                Passo = Passo.Riepilogo;
                ErroreRiepilogo = errore;
                Avvisa();
                return;
            }
            Cartella = p;
            DaContare = Totale;
            Contati = Salvati = Falliti = nonElencati = 0;
            Completato = DettagliDownload = false;
            fase = prima = 0;
            elenco = Elenco.No;
            riprendi = false;
            ErroreRiepilogo = null;
            FileCorrente = "";
            Passo = Passo.Download;
            Esito = Esito.Attivo;
            Titolo = T("Preparo il download…");
            Nota = null;
            Avvisa();

            if (DaImportare) { await Importa(p); return; }

            // come il .bat originale (--directory, --username e, se richiesto, ogni 3600 secondi), ma con cartelle Anno\Mese
            var a = ArgomentiComuni();
            foreach (var f in Scelte.Fonti)
            {
                a.AddRange(ArgomentiFonte(f));
                a.AddRange(new[] { "--directory", p });
                a.AddRange(ArgomentiScelte());
            }
            if (Minuti > 0) a.AddRange(new[] { "--watch-with-interval", (Minuti * 60).ToString() });
            await Avvia(true, a);
        }

        public async Task Ferma()
        {
            if (Esito != Esito.Attivo) return;
            interrotto = true;
            Esito = Esito.InFermata;
            Titolo = T("Mi fermo…");
            Nota = DaImportare ? null : T("Finisco il file in corso.");
            Avvisa();
            await ChiudiMotore(true);
            Fermato(T("Download fermato"), Completato ? null : T("Premi Riprendi per continuare: i file già scaricati vengono saltati."), false);
            interrottoDaUtente = true;
            Avvisa();
        }

        void Fermato(string titolo, string nota, bool dettagli)
        {
            Passo = Passo.Download;
            Esito = Esito.Fermo;
            interrottoDaUtente = false;
            Titolo = titolo;
            Nota = nota;
            DettagliDownload = dettagli;
            Avvisa();
        }

        /// <summary>Un passaggio completo è terminato senza errori del motore.</summary>
        void PassaggioFinito()
        {
            Completato = true;
            Contati = DaContare - nonElencati; // l'ultima lettura periodica può essere rimasta indietro
            FileCorrente = "";
        }

        void Fine()
        {
            PassaggioFinito();
            DettagliDownload = Falliti > 0;
            if (Falliti > 0)
            {
                Esito = Esito.Incompleto;
                Titolo = T("Mancano alcuni file");
                Nota = (Falliti == 1 ? T("1 file non è stato scaricato.") : N(Falliti) + T(" file non sono stati scaricati.")) +
                    T(" Premi Riprendi per riprovare solo quelli.") + (DaImportare ? "" : T(" Se restano fuori, possono essere danneggiati su iCloud."));
            }
            else
            {
                Esito = Esito.Finito;
                Titolo = T("Tutto scaricato");
                Nota = nonElencati > 0 ? T("iCloud ne conta ") + N(nonElencati) + T(" in più di quelli che mette a disposizione.") : null;
            }
            Avvisa();
        }

        // ------------------------------------------------------------ dialogo con il motore

        async Task Avvia(bool download, List<string> argomenti)
        {
            await ChiudiMotore(false);
            perDownload = download;
            interrotto = false;
            inviiPassword = 0;
            statoPrecedente = ultimoErrore = "";
            telefoniLetti.Clear();
            string problema = null;
            bool preparata = false;
            try
            {
                await Task.Run(delegate { area.Prepara(Numero); });
                preparata = true;
                bool libera = await Task.Run(delegate
                {
                    for (int i = 0; i < 20; i++) { if (Motore.PortaLibera(Numero)) return true; Thread.Sleep(250); }
                    return false;
                });
                if (chiuso) { LasciaSessione(); return; }
                if (!libera) problema = T("La porta 8080 di questo computer è occupata da un altro programma. Chiudilo e riprova.");
                else
                {
                    var m = new Motore(Numero, area.Exe, area.Temp(Numero), argomenti);
                    m.Riga += delegate(string r) { dispatcher.BeginInvoke(new Action(delegate { if (m == motore) Riga(r); })); };
                    m.Domanda += delegate(string d) { dispatcher.BeginInvoke(new Action(delegate { if (m == motore) ChiediCodice(d); })); };
                    motore = m;
                    m.Avvia();
                    timer.Start();
                    Attendi(m);
                }
            }
            catch (Exception ex)
            {
                if (motore != null) { motore.Dispose(); motore = null; }
                Annota(ex.ToString());
                problema = T("Non riesco ad avviare il motore di download. L'antivirus potrebbe averlo bloccato.");
            }
            if (problema == null) return;
            if (preparata) await Task.Run(new Action(LasciaSessione));
            if (!download) FallisciAccesso(problema, true); else Fermato(T("Download non avviato"), problema, true);
        }

        async void Attendi(Motore m)
        {
            int codice = await m.Fine;
            await dispatcher.InvokeAsync(delegate { }, DispatcherPriority.Background); // prima le ultime righe
            if (m != motore) return;
            timer.Stop();
            motore = null;
            await Spegni(m);
            await Terminato(codice);
        }

        Task Spegni(Motore m) { return Task.Run(delegate { m.Dispose(); LasciaSessione(); }); }

        void LasciaSessione() { if (dimenticato) area.NuovaSessione(Numero); else area.Rilascia(Numero); }

        async Task Terminato(int codice)
        {
            if (codice != 0 && !Adp && Regex.IsMatch(ultimoErrore, "ACCESS_DENIED|Advanced Data Protection"))
            {
                // Protezione avanzata dei dati: si riprova chiedendo il consenso su un dispositivo Apple
                Adp = true;
                await Ripeti();
                return;
            }
            if (codice != 0 && Regex.IsMatch(ultimoErrore, "Failed to (verify|send) two-(factor|step)"))
            {
                // un codice sbagliato chiude il motore: si riparte e Apple ne invia uno nuovo
                codiceErrato = ultimoErrore.Contains("verify");
                AttesaCodice = T("Codice non accettato. Ne chiedo uno nuovo…");
                Avvisa();
                await Ripeti();
                return;
            }
            if (elenco != Elenco.No) { await ElencoFinito(codice); return; }
            if (!perDownload)
            {
                ConteggiChiusi = true;
                if (Totale >= 0) { VaiAlRiepilogo(); await Continua(); }
                else FallisciAccesso(Spiega(ultimoErrore), true);
                return;
            }
            if (codice == 0) Fine();
            else Fermato(T("Download interrotto"), Spiega(ultimoErrore), true);
        }

        async Task Ripeti()
        {
            if (perDownload) await Scarica(); else if (elenco != Elenco.No) await Elenca(elenco); else await Conta();
        }

        void Annota(string r)
        {
            registro.Add(r);
            if (registro.Count > 1500) registro.RemoveRange(0, 500);
            MediaOnlineExtractor.Registro.Scrivi(Numero, r);
        }

        void Riga(string r)
        {
            Annota(r);

            Match m = RxTelefono.Match(r);
            if (m.Success) { telefoniLetti.Add(new KeyValuePair<string, string>(m.Groups[1].Value, m.Groups[2].Value.Trim())); return; }
            if (r.Contains("you're all set up"))
            {
                AttesaCodice = null;
                if (!perDownload) VaiAlRiepilogo();
                else { Passo = Passo.Download; Avvisa(); }
                return;
            }
            if (r.Contains("Plug in a security key"))
            {
                AttesaAccesso = T("Questo account usa una chiave di sicurezza: inseriscila nel computer e toccala.");
                Avvisa();
                return;
            }
            if (r.Contains("Approve the iCloud web access request"))
            {
                string avviso = T("Questo account usa la Protezione avanzata dei dati: approva la richiesta arrivata su iPhone, iPad o Mac.");
                if (perDownload) Nota = avviso; else if (Passo == Passo.Riepilogo) NotaRiepilogo = avviso; else AttesaAccesso = avviso;
                Avvisa();
                return;
            }
            if (elenco != Elenco.No && r.Trim().Length > 0 && r != "Albums:" && !Regex.IsMatch(r, @"^\d{4}-\d\d-\d\d ")) elencati.Add(r);
            if (r.Contains(" ERROR ") || r.Contains("Error:")) ultimoErrore = r;

            m = RxTotale.Match(r);
            if (m.Success)
            {
                int n = m.Groups[1].Value == "the first" ? 1 : int.Parse(m.Groups[1].Value);
                if (!perDownload) { Conteggio(n); return; }
                if (fase >= Scelte.Fonti.Count) fase = 0; // comincia un altro giro
                if (fase++ == 0)
                {
                    prima = Falliti = nonElencati = 0;
                    Completato = DettagliDownload = false;
                }
                else prima += totaleFase;
                totaleFase = n;
                Contati = prima;
                DaContare = fase < Scelte.Fonti.Count ? Math.Max(prima + n, Totale) : prima + n;
                Titolo = T("Scarico le foto…");
                Nota = null;
                Avvisa();
                return;
            }
            if (!perDownload) return;
            m = RxSalvato.Match(r);
            if (m.Success)
            {
                // la finestra si aggiorna con la lettura periodica, non a ogni file
                Salvati++;
                FileCorrente = Path.GetFileName(m.Groups[1].Value.Trim());
                return;
            }
            if (Regex.IsMatch(r, @"No space left|Errno 28\b|WinError 112")) { DiscoPieno(); return; }
            if (RxFallito.IsMatch(r)) { Falliti++; return; }
            m = RxDifferenza.Match(r);
            if (m.Success) { nonElencati += int.Parse(m.Groups[1].Value) - int.Parse(m.Groups[2].Value); return; }
            if (r.Contains("have been downloaded") && fase >= Scelte.Fonti.Count) { PassaggioFinito(); Avvisa(); }
        }

        async void DiscoPieno()
        {
            if (interrotto) return;
            interrotto = true;
            await ChiudiMotore(false);
            Fermato(T("Spazio esaurito"), T("Il disco è pieno. Libera spazio e premi Riprendi, oppure scegli una cartella su un altro disco."), true);
        }

        async void Conteggio(int n)
        {
            var m = motore;
            scadenzaVideo = DateTime.UtcNow.AddSeconds(60);
            if (!Scelte.TuttaLaLibreria) { Totale = Math.Max(0, Totale) + n; ConteggiChiusi = ++fase >= Scelte.Fonti.Count; }
            else if (Totale < 0) Totale = n;
            else { Video = n; ConteggiChiusi = true; }
            VaiAlRiepilogo();
            // il numero basta: interrompe l'elenco e passa all'album dei video, poi il motore esce da solo
            if (m != null) await m.Annulla();
        }

        async Task Controlla()
        {
            if (importatore != null) { LeggiImportazione(importatore); Avvisa(); return; }
            var m = motore;
            if (m == null || lettura) return;
            lettura = true;
            try
            {
                if (!perDownload && elenco == Elenco.No && !ConteggiChiusi && Totale >= 0 && Video < 0 && DateTime.UtcNow > scadenzaVideo)
                {
                    ConteggiChiusi = true;
                    await ChiudiMotore(false);
                    VaiAlRiepilogo();
                    await Continua();
                    return;
                }
                var s = await m.LeggiStato();
                if (s == null || m != motore) return;
                string precedente = statoPrecedente;
                statoPrecedente = s.State;
                if (s.State == "need_password")
                {
                    if (Password.Length == 0)
                    {
                        // account ricordato: la sessione salvata non basta più
                        await ChiudiMotore(false);
                        FallisciAccesso(T("La sessione Apple è scaduta. Scrivi di nuovo la password."), false);
                    }
                    else if (inviiPassword > 0 && s.Error != null)
                    {
                        string messaggio = Spiega(s.Error);
                        bool download = perDownload;
                        await ChiudiMotore(false);
                        if (download) Fermato(T("Download interrotto"), messaggio, true); else FallisciAccesso(messaggio, true);
                    }
                    else if (precedente != "need_password" && inviiPassword < 3)
                    {
                        inviiPassword++;
                        if (await m.InviaPassword(Password)) return;
                        Annota("Porta " + Motore.Indirizzo(Numero) + ":8080 occupata da un processo estraneo");
                        await ChiudiMotore(false);
                        FallisciAccesso(T("Un altro programma risponde al posto del motore di download: la password non è stata inviata. Chiudilo e riprova."), true);
                    }
                    return;
                }
                if (!perDownload || interrotto) return;
                if (s.State == "waiting")
                {
                    fase = 0; // il prossimo giro riparte dalla prima fonte, anche dopo un errore
                    bool bene = Completato && Falliti == 0;
                    Titolo = bene ? T("Tutto scaricato") : T("In attesa di riprovare");
                    Nota = T("Prossimo controllo tra ") + Math.Max(1, (s.WaitingSeconds + 59) / 60) + T(" min. Lascia aperto il programma.") +
                        (bene ? "" : "\n" + (Falliti > 0 ? N(Falliti) + T(" file non riusciti.") : Spiega(ultimoErrore)));
                }
                else if (s.Count > 0 && !Completato)
                {
                    Contati = Math.Max(Contati, prima + s.Counter);
                }
                Avvisa();
            }
            finally { lettura = false; }
        }

        /// <summary>Chiude il motore; con "dolce" lascia finire il file in corso per qualche secondo.</summary>
        async Task ChiudiMotore(bool dolce)
        {
            var t = importatore;
            if (t != null)
            {
                importatore = null;
                timer.Stop();
                t.Annulla();
                await Task.WhenAny(importazione, Task.Delay(10000)); // gli errori li legge Importa; un telefono bloccato può non rispondere
                return;
            }
            var m = motore;
            if (m == null) return;
            motore = null;
            timer.Stop();
            if (dolce && await m.Annulla()) await Task.WhenAny(m.Fine, Task.Delay(10000));
            await Spegni(m);
        }

        /// <summary>Chiude tutto; con "dimentica" cancella anche la sessione Apple di questo account.</summary>
        public async Task Chiudi(bool dimentica)
        {
            chiuso = true;
            dimenticato = dimentica;
            if (letto != null) letto.Annulla();
            await ChiudiMotore(false);
            Password = "";
            await Task.Run(delegate { area.Rimuovi(Numero); if (dimentica) area.NuovaSessione(Numero); else area.Cifra(Numero); });
        }

        /// <summary>Windows si sta spegnendo: niente attese, ma la sessione non resta in chiaro.</summary>
        public void ChiudiSubito()
        {
            bool dimentica = dimenticato = DaRicordare == null;
            chiuso = true;
            if (importatore != null) importatore.Annulla();
            if (motore != null) motore.Dispose();
            if (dimentica) area.NuovaSessione(Numero); else area.Cifra(Numero);
        }

        public string Registro { get { return string.Join(Environment.NewLine, registro); } }

        static string Spiega(string e)
        {
            e = e ?? "";
            if (e.Contains("-20101")) return T("Email o password non corretti.");
            if (e.Contains("-20209") || Regex.IsMatch(e, "locked", RegexOptions.IgnoreCase)) return T("Apple ha bloccato l'account per sicurezza. Va sbloccato su iforgot.apple.com.");
            if (e.Contains("Invalid email/password")) return T("Email o password non corretti."); // dopo: Apple scrive così anche per un account bloccato
            if (e.Contains("ACCESS_DENIED") || e.Contains("Advanced Data Protection"))
                return T("Apple nega l'accesso alle foto. Su iPhone: Impostazioni > nome > iCloud. Attiva \"Accedi ai dati di iCloud sul web\", poi riprova e approva la richiesta che arriva sul telefono.");
            if (e.Contains("Web access to iCloud data is disabled")) return T("Su iPhone attiva Impostazioni > nome > iCloud > \"Accedi ai dati di iCloud sul web\", poi riprova.");
            if (e.Contains("web access approval")) return T("La richiesta non è stata approvata in tempo. Riprova e approvala su iPhone, iPad o Mac.");
            if (e.Contains("KeyError") || e.Contains("Unknown library")) return T("Un album o una libreria scelti non esistono più. Apri Opzioni e scegli di nuovo.");
            if (e.Contains("indexing")) return T("iCloud sta ancora preparando la libreria foto. Riprova più tardi.");
            if (e.Contains("iCloud listed only")) return T("iCloud ha interrotto l'elenco prima della fine. Premi Riprendi per scaricare il resto.");
            if (e.Contains("503") || e.Contains("Service Temporarily")) return T("Apple al momento non risponde. Riprova tra qualche minuto.");
            if (Regex.IsMatch(e, "connect|Max retries|resolve|timed out|timeout", RegexOptions.IgnoreCase)) return T("Connessione a iCloud non riuscita. Controlla Internet e riprova.");
            e = Regex.Replace(e, @"^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d ERROR\s+", "").Trim();
            return e.Length == 0 ? T("Il motore di download si è chiuso senza spiegazioni. Riprova.") : T("Apple o il motore di download hanno risposto: ") + e;
        }
    }
}
