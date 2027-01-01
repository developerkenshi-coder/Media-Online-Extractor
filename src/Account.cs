using System;
using System.Collections.Generic;
using System.ComponentModel;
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
    public enum Servizio { ICloud, Google }

    public enum Passo { Accesso, Codice, Esportazione, Riepilogo, Download }

    public enum Esito { Attivo, InFermata, Fermo, Incompleto, Finito }

    /// <summary>
    /// Un account iCloud (motore icloudpd) o Google (esportazione di Takeout) con la sua cartella. Non conosce la finestra:
    /// espone solo lo stato da mostrare e segnala i cambiamenti con Cambiato. Vive sul thread della finestra.
    /// </summary>
    public sealed class Account : INotifyPropertyChanged
    {
        static readonly CultureInfo It = CultureInfo.GetCultureInfo("it-IT");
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
        Takeout takeout;
        Task importazione;
        bool perDownload, codiceErrato, interrotto, lettura, chiuso;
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
        // riepilogo
        public string NotaRiepilogo;
        public int Totale = -1, Video = -1;
        public bool ConteggiChiusi, OgniOra, InAvvio;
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

        /// <summary>Null se l'account non va conservato.</summary>
        public Ricordo DaRicordare
        {
            get
            {
                if (!Ricorda || EmailCollegata == null) return null;
                return new Ricordo { Numero = Numero, Email = EmailCollegata, Servizio = Servizio, Destinazione = Destinazione, OgniOra = OgniOra };
            }
        }

        public void Carica(Ricordo r)
        {
            Email = EmailCollegata = r.Email;
            Servizio = r.Servizio;
            ServizioScelto = Ricorda = true;
            Destinazione = r.Destinazione ?? "";
            OgniOra = r.OgniOra;
            if (Google) Passo = Passo.Esportazione;
        }

        public string Nome { get { return Email.Trim().Length == 0 ? "Nuovo account" : Email.Trim(); } }

        public string RigaElenco { get { return (Email.Trim().Length == 0 ? "" : Google ? "Google · " : "iCloud · ") + Riassunto; } }

        public string Riassunto
        {
            get
            {
                switch (Passo)
                {
                    case Passo.Accesso:
                        return AttesaAccesso != null ? "Accesso in corso" : ErroreAccesso != null ? "Accesso non riuscito" : "Da collegare";
                    case Passo.Codice:
                        return AttesaCodice != null ? "Verifica del codice" : "Serve il codice";
                    case Passo.Esportazione:
                        return ErroreEsportazione != null ? "File non leggibili" : Zip.Count > 0 ? "File trovati: " + N(Zip.Count) : "In attesa dei file";
                    case Passo.Riepilogo:
                        return Totale < 0 ? "Conto foto e video" : Totale == 0 ? "Nessuna foto" : "Pronto: " + N(Totale) + " elementi";
                    default:
                        if (Esito == Esito.Finito) return "Completato";
                        if (Esito == Esito.Incompleto) return "File mancanti: " + N(Falliti);
                        if (Esito == Esito.Fermo) return "Fermo al " + Percento + "%";
                        if (Completato && Falliti == 0) return "Completato, ricontrolla ogni ora";
                        return Contati == 0 ? "Preparo il download" : Percento + "%, " + N(Contati) + " di " + N(DaContare);
                }
            }
        }

        public bool ServeAttenzione
        {
            get
            {
                return (Passo == Passo.Codice && AttesaCodice == null) || (Passo == Passo.Accesso && ErroreAccesso != null) ||
                    (Passo == Passo.Esportazione && Zip.Count > 0) ||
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

        public static string N(int n) { return n.ToString("N0", It); }

        // ------------------------------------------------------------ accesso

        public async Task Accedi()
        {
            if (AttesaAccesso != null) return;
            string e = Email.Trim();
            if (!Regex.IsMatch(e, @"^[^\s@]+@[^\s@]+$") || e.StartsWith("-")) { FallisciAccesso("Scrivi l'indirizzo email completo dell'account.", false); return; }
            if (altri(this).Any(a => a.Servizio == Servizio && string.Equals(a.Email.Trim(), e, StringComparison.OrdinalIgnoreCase) && (a.Passo != Passo.Accesso || a.AttesaAccesso != null)))
            {
                FallisciAccesso("Questo account è già nell'elenco.", false);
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
            if (Password.Length == 0 && e != EmailCollegata) { FallisciAccesso("Scrivi la password dell'account Apple.", false); return; }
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
            AttesaAccesso = "Collegamento ad Apple in corso. Può servire fino a un minuto.";
            ErroreAccesso = null;
            Avvisa();
            string vuota = Path.Combine(area.Cartella(Numero), "conteggio");
            Directory.CreateDirectory(vuota);
            var a = ArgomentiComuni();
            a.AddRange(new[] { "--username", Email, "--directory", vuota, "--dry-run" });
            a.AddRange(new[] { "--username", Email, "--directory", vuota, "--dry-run", "--album", "Videos" });
            await Avvia(false, a);
        }

        List<string> ArgomentiComuni()
        {
            return new List<string> {
                "--password-provider", "webui", "--mfa-provider", "console",
                "--webui-host", Motore.Indirizzo(Numero), "--webui-api",
                "--log-level", "info", "--no-progress-bar",
                "--folder-structure", "{:%Y/%m}", // Anno\Mese, senza cartelle per giorno
                "--cookie-directory", area.Sessione(Numero) };
        }

        void FallisciAccesso(string testo, bool dettagli)
        {
            Passo = Passo.Accesso;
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
            codiceErrato = false;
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
            if (domanda.Contains("over SMS")) IstruzioniCodice = "Scrivi il codice di 6 cifre arrivato via SMS al numero " + SmsScelto + ".";
            else if (SoloScelta) IstruzioniCodice = "Scegli qui sotto dove ricevere il codice.";
            else IstruzioniCodice = "Un avviso è arrivato su iPhone, iPad o Mac: tocca Consenti e scrivi qui le 6 cifre.";
            Telefoni = domanda.Contains("device index") || SoloScelta
                ? telefoniLetti.Select(t => new KeyValuePair<string, string>(t.Key, t.Value.Replace("SMS to ", ""))).ToList()
                : new List<KeyValuePair<string, string>>();
            telefoniLetti.Clear();
            ErroreCodice = codiceErrato ? "Codice non corretto. Apple ne ha inviato uno nuovo: usa l'ultimo arrivato." : null;
            codiceErrato = false;
            Avvisa();
        }

        public void InviaCodice()
        {
            if (Passo != Passo.Codice || AttesaCodice != null || SoloScelta) return;
            ErroreCodice = Codice.Length == 6 ? null : "Il codice è di 6 cifre.";
            if (ErroreCodice == null)
            {
                AttesaCodice = "Verifica del codice in corso…";
                if (motore != null) motore.Rispondi(Codice);
            }
            Avvisa();
        }

        public void InviaSms(KeyValuePair<string, string> telefono)
        {
            SmsScelto = telefono.Value;
            ErroreCodice = null;
            AttesaCodice = "Invio dell'SMS in corso…";
            if (motore != null) motore.Rispondi(telefono.Key);
            Avvisa();
        }

        // ------------------------------------------------------------ riepilogo

        void VaiAlRiepilogo()
        {
            if (Passo != Passo.Riepilogo)
            {
                Passo = Passo.Riepilogo;
                EmailCollegata = Email;
                AttesaAccesso = AttesaCodice = ErroreRiepilogo = null;
                if (Destinazione.Length == 0) Destinazione = CartellaProposta();
            }
            Avvisa();
        }

        string CartellaProposta()
        {
            string radice = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), Google ? "Foto Google" : "Foto iCloud");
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
                if (!Path.IsPathRooted(p) || p.StartsWith("-")) return "Scegli una cartella con Sfoglia.";
                Directory.CreateDirectory(p);
                string prova = Path.Combine(p, ".prova-" + Guid.NewGuid().ToString("N"));
                using (new FileStream(prova, FileMode.CreateNew, FileAccess.Write, FileShare.None, 1, FileOptions.DeleteOnClose)) { }
                return null;
            }
            catch (Exception) { return "Non riesco a scrivere in questa cartella. Scegline un'altra."; }
        }

        // ------------------------------------------------------------ esportazione di Google

        /// <summary>Cerca le esportazioni già scaricate. Con più account Google non si sa di chi sono: le sceglie l'utente.</summary>
        public async Task CercaZip()
        {
            if (Passo != Passo.Esportazione || ZipScelti) return;
            var trovati = altri(this).Any(a => a.Google) ? new List<string>() : await Task.Run(delegate { return Takeout.Cerca(); });
            if (chiuso || Passo != Passo.Esportazione || ZipScelti || trovati.SequenceEqual(Zip)) return;
            Zip = trovati;
            ErroreEsportazione = null;
            Avvisa();
        }

        public void ScegliZip(IEnumerable<string> file)
        {
            Zip = file.OrderBy(f => f, StringComparer.OrdinalIgnoreCase).ToList();
            ZipScelti = true;
            ErroreEsportazione = null;
            Avvisa();
        }

        /// <summary>Torna alla scelta dei file, anche per importare un'esportazione nuova.</summary>
        public void CambiaZip()
        {
            Zip = new List<string>();
            ZipScelti = false;
            ErroreEsportazione = null;
            Passo = Passo.Esportazione;
            Avvisa();
        }

        /// <summary>Legge gli zip e conta foto e video, senza estrarre nulla.</summary>
        public async Task UsaZip()
        {
            if (Passo != Passo.Esportazione || Zip.Count == 0) return;
            Totale = Video = -1;
            ConteggiChiusi = false;
            NotaRiepilogo = null;
            VaiAlRiepilogo();
            var scelti = Zip;
            var t = new Takeout(scelti);
            string errore = null;
            try { await Task.Run(delegate { t.Conta(); }); }
            catch (Exception ex) { registro.Add(ex.ToString()); errore = ex.Message; }
            if (chiuso || scelti != Zip) return;
            if (errore == null && t.Totale == 0) errore = "In questi file non ci sono foto o video di Google Foto.";
            if (errore != null)
            {
                Passo = Passo.Esportazione;
                ErroreEsportazione = errore;
                Avvisa();
                return;
            }
            Totale = t.Totale;
            Video = t.Video;
            ConteggiChiusi = true;
            NotaRiepilogo = t.Avvertenza ?? "Alla fine restano solo foto e video: i file zip importati vanno nel Cestino.";
            Avvisa();
        }

        async Task Importa(string p)
        {
            interrotto = false;
            Titolo = "Ordino le foto…";
            var t = takeout = new Takeout(Zip);
            importazione = Task.Run(delegate { t.Importa(p); });
            timer.Start();
            string errore = null;
            try { await importazione; }
            catch (Exception ex) { registro.Add(ex.ToString()); errore = ex.Message; }
            registro.AddRange(t.Errori);
            LeggiImportazione(t);
            if (t != takeout) return; // fermata: lo stato lo scrive chi l'ha fermata
            takeout = null;
            timer.Stop();
            if (t.DiscoPieno) { Fermato("Spazio esaurito", "Il disco è pieno. Libera spazio e premi Riprendi, oppure scegli una cartella su un altro disco.", true); return; }
            if (errore != null) { Fermato("Importazione interrotta", errore, true); return; }
            Fine();
            Nota = Falliti > 0 ? Nota + " I file zip sono stati conservati." : t.Cestina();
            Avvisa();
        }

        void LeggiImportazione(Takeout t)
        {
            if (t.Totale > 0) DaContare = t.Totale;
            Contati = t.Fatti;
            Salvati = t.Salvati;
            Falliti = t.Falliti;
            FileCorrente = t.FileCorrente;
        }

        // ------------------------------------------------------------ download

        public async Task Scarica()
        {
            if (InAvvio) return;
            InAvvio = true;
            Avvisa();
            string p = Destinazione.Trim();
            string errore = p.Length > 0 && !CartellaLibera(p) ? "Un altro account usa già questa cartella. Scegline una diversa." : null;
            if (errore == null) errore = await Task.Run(delegate { return ProvaCartella(p); });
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
            FileCorrente = "";
            Passo = Passo.Download;
            Esito = Esito.Attivo;
            Titolo = "Preparo il download…";
            Nota = null;
            Avvisa();

            if (Google) { await Importa(p); return; }

            // come il .bat originale (--directory, --username e, se richiesto, ogni 3600 secondi), ma con cartelle Anno\Mese
            var a = ArgomentiComuni();
            a.AddRange(new[] { "--username", Email, "--directory", p });
            if (OgniOra) a.AddRange(new[] { "--watch-with-interval", "3600" });
            await Avvia(true, a);
        }

        public async Task Ferma()
        {
            if (Esito != Esito.Attivo) return;
            interrotto = true;
            Esito = Esito.InFermata;
            Titolo = "Mi fermo…";
            Nota = Google ? null : "Finisco il file in corso.";
            Avvisa();
            await ChiudiMotore(true);
            Fermato("Download fermato", Completato ? null : "Premi Riprendi per continuare: i file già scaricati vengono saltati.", false);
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
                Titolo = "Mancano alcuni file";
                Nota = (Falliti == 1 ? "1 file non è stato scaricato." : N(Falliti) + " file non sono stati scaricati.") +
                    " Premi Riprendi per riprovare solo quelli." + (Google ? "" : " Se restano fuori, possono essere danneggiati su iCloud.");
            }
            else
            {
                Esito = Esito.Finito;
                Titolo = "Tutto scaricato";
                Nota = nonElencati > 0 ? "iCloud ne conta " + N(nonElencati) + " in più di quelli che mette a disposizione." : null;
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
            try
            {
                await Task.Run(delegate { area.Prepara(Numero); });
                bool libera = await Task.Run(delegate
                {
                    for (int i = 0; i < 20; i++) { if (Motore.PortaLibera(Numero)) return true; Thread.Sleep(250); }
                    return false;
                });
                if (chiuso) return;
                if (!libera) problema = "La porta 8080 di questo computer è occupata da un altro programma. Chiudilo e riprova.";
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
                registro.Add(ex.ToString());
                problema = "Non riesco ad avviare il motore di download. L'antivirus potrebbe averlo bloccato.";
            }
            if (problema == null) return;
            if (!download) FallisciAccesso(problema, true); else Fermato("Download non avviato", problema, true);
        }

        async void Attendi(Motore m)
        {
            int codice = await m.Fine;
            await dispatcher.InvokeAsync(delegate { }, DispatcherPriority.Background); // prima le ultime righe
            if (m != motore) return;
            timer.Stop();
            motore = null;
            m.Dispose();
            await Terminato(codice);
        }

        async Task Terminato(int codice)
        {
            if (codice != 0 && Regex.IsMatch(ultimoErrore, "Failed to (verify|send) two-(factor|step)"))
            {
                // un codice sbagliato chiude il motore: si riparte e Apple ne invia uno nuovo
                codiceErrato = ultimoErrore.Contains("verify");
                AttesaCodice = "Codice non accettato. Ne chiedo uno nuovo…";
                Avvisa();
                if (perDownload) await Scarica(); else await Conta();
                return;
            }
            if (!perDownload)
            {
                ConteggiChiusi = true;
                if (Totale >= 0) VaiAlRiepilogo();
                else FallisciAccesso(Spiega(ultimoErrore), true);
                return;
            }
            if (codice == 0) Fine();
            else Fermato("Download interrotto", Spiega(ultimoErrore), true);
        }

        void Riga(string r)
        {
            registro.Add(r);
            if (registro.Count > 1500) registro.RemoveRange(0, 500);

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
                AttesaAccesso = "Questo account usa una chiave di sicurezza: inseriscila nel computer e toccala.";
                Avvisa();
                return;
            }
            if (r.Contains(" ERROR ") || r.Contains("Error:")) ultimoErrore = r;

            m = RxTotale.Match(r);
            if (m.Success)
            {
                int n = m.Groups[1].Value == "the first" ? 1 : int.Parse(m.Groups[1].Value);
                if (!perDownload) { Conteggio(n); return; }
                DaContare = n;
                Contati = Falliti = nonElencati = 0;
                Completato = DettagliDownload = false;
                Titolo = "Scarico le foto…";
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
            if (m.Success) { nonElencati = int.Parse(m.Groups[1].Value) - int.Parse(m.Groups[2].Value); return; }
            if (r.Contains("have been downloaded")) { PassaggioFinito(); Avvisa(); }
        }

        async void DiscoPieno()
        {
            if (interrotto) return;
            interrotto = true;
            await ChiudiMotore(false);
            Fermato("Spazio esaurito", "Il disco è pieno. Libera spazio e premi Riprendi, oppure scegli una cartella su un altro disco.", true);
        }

        async void Conteggio(int n)
        {
            var m = motore;
            if (Totale < 0) { Totale = n; scadenzaVideo = DateTime.UtcNow.AddSeconds(60); }
            else { Video = n; ConteggiChiusi = true; }
            VaiAlRiepilogo();
            // il numero basta: interrompe l'elenco e passa all'album dei video, poi il motore esce da solo
            if (m != null) await m.Annulla();
        }

        async Task Controlla()
        {
            if (takeout != null) { LeggiImportazione(takeout); Avvisa(); return; }
            var m = motore;
            if (m == null || lettura) return;
            lettura = true;
            try
            {
                if (!perDownload && Totale >= 0 && Video < 0 && DateTime.UtcNow > scadenzaVideo)
                {
                    ConteggiChiusi = true;
                    await ChiudiMotore(false);
                    VaiAlRiepilogo();
                    return;
                }
                var s = await m.LeggiStato();
                if (s == null || m != motore) return;
                string prima = statoPrecedente;
                statoPrecedente = s.State;
                if (s.State == "need_password")
                {
                    if (Password.Length == 0)
                    {
                        // account ricordato: la sessione salvata non basta più
                        await ChiudiMotore(false);
                        FallisciAccesso("La sessione Apple è scaduta. Scrivi di nuovo la password.", false);
                    }
                    else if (inviiPassword > 0 && s.Error != null)
                    {
                        string messaggio = Spiega(s.Error);
                        bool download = perDownload;
                        await ChiudiMotore(false);
                        if (download) Fermato("Download interrotto", messaggio, true); else FallisciAccesso(messaggio, true);
                    }
                    else if (prima != "need_password" && inviiPassword < 3)
                    {
                        inviiPassword++;
                        await m.InviaPassword(Password);
                    }
                    return;
                }
                if (!perDownload || interrotto) return;
                if (s.State == "waiting")
                {
                    bool bene = Completato && Falliti == 0;
                    Titolo = bene ? "Tutto scaricato" : "In attesa di riprovare";
                    Nota = "Prossimo controllo tra " + Math.Max(1, (s.WaitingSeconds + 59) / 60) + " min. Lascia aperto il programma." +
                        (bene ? "" : "\n" + (Falliti > 0 ? N(Falliti) + " file non riusciti." : Spiega(ultimoErrore)));
                }
                else if (s.Count > 0 && !Completato)
                {
                    DaContare = s.Count;
                    Contati = Math.Max(Contati, s.Counter);
                }
                Avvisa();
            }
            finally { lettura = false; }
        }

        /// <summary>Chiude il motore; con "dolce" lascia finire il file in corso per qualche secondo.</summary>
        async Task ChiudiMotore(bool dolce)
        {
            var t = takeout;
            if (t != null)
            {
                takeout = null;
                timer.Stop();
                t.Annulla();
                await Task.WhenAny(importazione); // gli errori li legge Importa
                return;
            }
            var m = motore;
            if (m == null) return;
            motore = null;
            timer.Stop();
            if (dolce && await m.Annulla()) await Task.WhenAny(m.Fine, Task.Delay(10000));
            await Task.Run(delegate { m.Dispose(); });
        }

        /// <summary>Chiude tutto; con "dimentica" cancella anche la sessione Apple di questo account.</summary>
        public async Task Chiudi(bool dimentica)
        {
            chiuso = true;
            await ChiudiMotore(false);
            Password = "";
            await Task.Run(delegate { area.Rimuovi(Numero); if (dimentica) area.NuovaSessione(Numero); });
        }

        public string Registro { get { return string.Join(Environment.NewLine, registro); } }

        static string Spiega(string e)
        {
            e = e ?? "";
            if (e.Contains("-20101") || e.Contains("Invalid email/password")) return "Email o password non corretti.";
            if (e.Contains("-20209") || Regex.IsMatch(e, "locked", RegexOptions.IgnoreCase)) return "Apple ha bloccato l'account per sicurezza. Va sbloccato su iforgot.apple.com.";
            if (e.Contains("ACCESS_DENIED") || e.Contains("Advanced Data Protection"))
                return "Apple nega l'accesso alle foto. Su iPhone: Impostazioni > nome > iCloud. Attiva \"Accedi ai dati di iCloud sul web\" e disattiva \"Protezione avanzata dei dati\", poi riprova.";
            if (e.Contains("indexing")) return "iCloud sta ancora preparando la libreria foto. Riprova più tardi.";
            if (e.Contains("iCloud listed only")) return "iCloud ha interrotto l'elenco prima della fine. Premi Riprendi per scaricare il resto.";
            if (e.Contains("503") || e.Contains("Service Temporarily")) return "Apple al momento non risponde. Riprova tra qualche minuto.";
            if (Regex.IsMatch(e, "connect|Max retries|resolve|timed out|timeout", RegexOptions.IgnoreCase)) return "Connessione a iCloud non riuscita. Controlla Internet e riprova.";
            e = Regex.Replace(e, @"^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d ERROR\s+", "").Trim();
            return e.Length == 0 ? "Il motore di download si è chiuso senza spiegazioni. Riprova." : "Apple o il motore di download hanno risposto: " + e;
        }
    }
}
