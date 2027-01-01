using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Shell;
using System.Windows.Threading;

[assembly: AssemblyTitle("Media Online Extractor")]
[assembly: AssemblyProduct("Media Online Extractor")]
[assembly: AssemblyVersion("2.0.0.0")]

namespace MediaOnlineExtractor
{
    static class Programma
    {
        [STAThread]
        static void Main()
        {
            bool prima;
            using (var mostra = new EventWaitHandle(false, EventResetMode.AutoReset, "Local\\" + AreaTemporanea.Prefisso + "mostra"))
            using (new Mutex(true, "Local\\" + AreaTemporanea.Prefisso + "istanza-unica", out prima))
            {
                if (!prima)
                {
                    // già aperto, forse in background: gli chiede di mostrarsi e gli cede il primo piano
                    AllowSetForegroundWindow(-1);
                    mostra.Set();
                    return;
                }
                var app = new Application();
                Window w;
                using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("finestra.xaml"))
                    w = (Window)XamlReader.Load(s);
                var finestra = new Finestra(w);
                ThreadPool.RegisterWaitForSingleObject(mostra, delegate { w.Dispatcher.BeginInvoke(new Action(finestra.Riapri)); }, null, -1, false);
#if PROVA
                FotoDiProva(w);
#endif
                app.Run(w);
            }
        }
        [DllImport("user32.dll")] static extern bool AllowSetForegroundWindow(int processo);

#if PROVA
        // solo nella versione di test: disegna la finestra su file quando lo script lo chiede
        static void FotoDiProva(Window w)
        {
            string richiesta = Environment.GetEnvironmentVariable("FINTO_FOTO");
            if (richiesta == null) return;
            var t = new DispatcherTimer();
            t.Interval = TimeSpan.FromMilliseconds(100);
            t.Tick += delegate
            {
                if (!File.Exists(richiesta)) return;
                string uscita = File.ReadAllText(richiesta);
                var radice = (FrameworkElement)w.Content;
                var b = new RenderTargetBitmap((int)(radice.ActualWidth * 1.25), (int)(radice.ActualHeight * 1.25), 120, 120, PixelFormats.Pbgra32);
                b.Render(radice);
                var e = new PngBitmapEncoder();
                e.Frames.Add(BitmapFrame.Create(b));
                using (var f = File.Create(uscita)) e.Save(f);
                File.Delete(richiesta);
            };
            t.Start();
        }
#endif
    }

    /// <summary>Mostra l'elenco degli account e i passi di quello selezionato.</summary>
    sealed class Finestra
    {
        const int MassimoAccount = 20;

        readonly Window w;
        readonly Scena scena;
        readonly AreaTemporanea area = new AreaTemporanea();
        readonly ObservableCollection<Account> elenco = new ObservableCollection<Account>();
        readonly ListBox lista;
        readonly TextBox email, codice, destinazione;
        readonly PasswordBox password;
        readonly CheckBox ogniOra, ricorda;
        readonly RadioButton iCloud, google;
        readonly System.Windows.Forms.NotifyIcon icona;
        readonly HashSet<Account> avvisati = new HashSet<Account>(); // già segnalati mentre la finestra era nascosta

        Account scelto;
        Account mostrato;      // ultimo disegnato, per spostare il cursore solo quando cambia pagina
        Passo passoMostrato;
        bool disegno, chiusura;
        List<KeyValuePair<string, string>> telefoniMostrati;

        T F<T>(string nome) where T : class { return (T)w.FindName(nome); }
        Button B(string nome) { return F<Button>(nome); }
        void Testo(string nome, string testo) { F<TextBlock>(nome).Text = testo ?? ""; }
        void Mostra(string nome, bool si) { F<UIElement>(nome).Visibility = si ? Visibility.Visible : Visibility.Collapsed; }
        /// <summary>Testo che compare solo quando c'è qualcosa da dire.</summary>
        void Avviso(string nome, string testo) { Testo(nome, testo); Mostra(nome, testo != null); }

        public Finestra(Window finestra)
        {
            w = finestra;
            scena = new Scena(w);
            lista = F<ListBox>("Accounts");
            email = F<TextBox>("Email");
            password = F<PasswordBox>("Password");
            codice = F<TextBox>("Code");
            destinazione = F<TextBox>("Destination");
            ogniOra = F<CheckBox>("Watch");
            ricorda = F<CheckBox>("Remember");
            iCloud = F<RadioButton>("ServiceICloud");
            google = F<RadioButton>("ServiceGoogle");
            using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("icona.ico"))
                w.Icon = BitmapFrame.Create(s, BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
            using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("icona.ico"))
                icona = new System.Windows.Forms.NotifyIcon { Icon = new System.Drawing.Icon(s, System.Windows.Forms.SystemInformation.SmallIconSize), Text = w.Title };
            icona.ContextMenuStrip = new System.Windows.Forms.ContextMenuStrip();
            icona.ContextMenuStrip.Items.Add("Apri", null, delegate { Riapri(); });
            icona.ContextMenuStrip.Items.Add("Chiudi del tutto", null, async delegate { if (InCorso() > 0) { Riapri(); ChiediChiusura(); } else await Esci(); });
            icona.DoubleClick += delegate { Riapri(); };
            icona.BalloonTipClicked += delegate { Riapri(); };
            icona.Visible = true;
            w.TaskbarItemInfo = new TaskbarItemInfo();

            lista.ItemsSource = elenco;
            lista.SelectionChanged += delegate
            {
                if (lista.SelectedItem == null) return;
                scelto = (Account)lista.SelectedItem;
                Disegna();
                Generale();
            };
            B("AddButton").Click += delegate { Aggiungi(); };

            email.TextChanged += delegate { if (disegno) return; scelto.ScriviEmail(email.Text); Disegna(); };
            password.PasswordChanged += delegate { if (!disegno) scelto.Password = password.Password; };
            codice.TextChanged += delegate { PulisciCodice(); if (!disegno) scelto.Codice = codice.Text; };
            destinazione.TextChanged += delegate { if (!disegno) { scelto.Destinazione = destinazione.Text; scelto.ErroreRiepilogo = null; Avviso("SummaryError", null); } InfoDestinazione(); };
            // Checked e Unchecked, non Click: valgono anche per le tecnologie assistive
            RoutedEventHandler spunta = delegate { if (!disegno) { scelto.OgniOra = ogniOra.IsChecked == true; Salva(); } };
            ogniOra.Checked += spunta;
            ogniOra.Unchecked += spunta;
            RoutedEventHandler ricordami = delegate { if (!disegno) { scelto.Ricorda = ricorda.IsChecked == true; Salva(); } };
            ricorda.Checked += ricordami;
            ricorda.Unchecked += ricordami;
            iCloud.Checked += delegate { ScegliServizio(Servizio.ICloud); };
            google.Checked += delegate { ScegliServizio(Servizio.Google); };

            email.KeyDown += async delegate(object s, KeyEventArgs e) { if (e.Key != Key.Enter) return; if (scelto.Google) await scelto.Accedi(); else password.Focus(); };
            password.KeyDown += async delegate(object s, KeyEventArgs e) { if (e.Key == Key.Enter) await scelto.Accedi(); };
            codice.KeyDown += delegate(object s, KeyEventArgs e) { if (e.Key == Key.Enter) scelto.InviaCodice(); };

            B("LoginButton").Click += async delegate { await scelto.Accedi(); };
            B("LoginCancel").Click += async delegate { await AnnullaAccesso(); };
            B("CodeButton").Click += delegate { scelto.InviaCodice(); };
            B("CodeBack").Click += async delegate { await scelto.TornaAllAccesso(); };
            B("OpenTakeout").Click += delegate { Apri("https://takeout.google.com/settings/takeout/custom/photos"); };
            B("ChooseZips").Click += delegate { ScegliZip(); };
            B("UseZips").Click += async delegate { await scelto.UsaZip(); };
            B("ChangeZips").Click += delegate { scelto.CambiaZip(); };
            B("ExportLogout").Click += async delegate { await Togli(scelto); };
            B("BrowseButton").Click += delegate { Sfoglia(); };
            B("StartButton").Click += async delegate { await scelto.Scarica(); };
            B("StartAll").Click += async delegate { await ScaricaTutti(); };
            B("SummaryLogout").Click += async delegate { await Togli(scelto); };
            B("ProgressLogout").Click += async delegate { await Togli(scelto); };
            B("MainAction").Click += async delegate { await AzionePrimaria(); };
            B("SideAction").Click += async delegate { await AzioneSecondaria(); };
            B("LoginCopy").Click += delegate { CopiaRegistro(); };
            B("ProgressCopy").Click += delegate { CopiaRegistro(); };
            w.Closing += InChiusura;
            B("CloseHide").Click += delegate { Nascondi(); };
            B("CloseExit").Click += async delegate { await Esci(); };
            B("CloseCancel").Click += delegate { Mostra("CloseOverlay", false); };
            // spegnimento del PC: nessuna domanda, i motori si chiudono con il programma
            Application.Current.SessionEnding += delegate { Salva(); chiusura = true; icona.Visible = false; };
            w.Loaded += delegate { email.Focus(); };
            var cerca = new DispatcherTimer { Interval = TimeSpan.FromSeconds(3) };
            cerca.Tick += async delegate { await Task.WhenAll(elenco.ToList().Select(a => a.CercaZip())); };
            cerca.Start();
            Ripristina();
        }

        // ------------------------------------------------------------ account ricordati

        async void Ripristina()
        {
            var ricordi = Memoria.Leggi(MassimoAccount);
            area.TieniSessioni(ricordi.Select(r => r.Numero));
            foreach (var r in ricordi) Nuovo(r.Numero).Carica(r);
            if (elenco.Count == 0) { Aggiungi(); return; }
            lista.SelectedIndex = 0;
            await Task.WhenAll(elenco.Where(a => !a.Google).ToList().Select(a => a.Accedi()));
        }

        void Salva()
        {
            if (chiusura) return;
            Mostra("RememberError", !Memoria.Scrivi(elenco.Select(a => a.DaRicordare).Where(r => r != null).ToList()));
        }

        void ScegliServizio(Servizio s)
        {
            if (disegno) return;
            scelto.Servizio = s;
            scelto.ServizioScelto = true;
            scelto.ErroreAccesso = null;
            Disegna();
        }

        // ------------------------------------------------------------ elenco

        void Aggiungi()
        {
            // un solo modulo vuoto alla volta
            var vuoto = elenco.FirstOrDefault(a => a.Passo == Passo.Accesso && a.AttesaAccesso == null && a.Email.Trim().Length == 0);
            if (vuoto == null)
            {
                int n = Enumerable.Range(1, MassimoAccount).FirstOrDefault(i => elenco.All(a => a.Numero != i));
                if (n == 0) return;
                vuoto = Nuovo(n);
            }
            lista.SelectedItem = vuoto;
            lista.ScrollIntoView(vuoto);
            email.Focus();
            Generale();
        }

        Account Nuovo(int numero)
        {
            var nuovo = new Account(numero, w.Dispatcher, area, uno => elenco.Where(a => a != uno));
            nuovo.Cambiato += delegate(Account a) { if (chiusura) return; if (a == scelto) Disegna(); Generale(); };
            elenco.Add(nuovo);
            return nuovo;
        }

        async Task Togli(Account a)
        {
            await a.Chiudi(true);
            if (chiusura) return;
            int i = elenco.IndexOf(a);
            if (i < 0) return;
            elenco.RemoveAt(i);
            if (elenco.Count == 0) Aggiungi(); else lista.SelectedIndex = Math.Min(i, elenco.Count - 1);
            Generale();
        }

        async Task AnnullaAccesso()
        {
            if (scelto.AttesaAccesso != null) await scelto.TornaAllAccesso();
            else await Togli(scelto);
        }

        async Task ScaricaTutti()
        {
            // partono tutti insieme: ogni account ha il suo motore
            await Task.WhenAll(elenco.Where(a => a.Pronto).ToList().Select(a => a.Scarica()));
        }

        /// <summary>Stato complessivo: riga sotto l'elenco, barra delle applicazioni, sospensione del PC.</summary>
        void Generale()
        {
            var dl = elenco.Where(a => a.Passo == Passo.Download).ToList();
            bool attivi = dl.Any(a => a.Scaricando);
            long fatti = dl.Sum(a => (long)a.Contati), tutti = dl.Sum(a => (long)a.DaContare);
            bool finiti = dl.Count > 0 && dl.All(a => a.Percento == 100);
            int pc = finiti ? 100 : tutti == 0 ? 0 : (int)Math.Min(99, 100 * fatti / tutti);
            Avviso("Overall", dl.Count < 2 ? null : "In tutto " + pc + "%, " + Account.N((int)fatti) + " di " + Account.N((int)tutti));
            w.TaskbarItemInfo.ProgressState = dl.Count == 0 ? TaskbarItemProgressState.None : attivi || finiti ? TaskbarItemProgressState.Normal : TaskbarItemProgressState.Paused;
            w.TaskbarItemInfo.ProgressValue = pc / 100.0;
            B("AddButton").IsEnabled = elenco.Count < MassimoAccount;
            TieniSveglio(attivi);
            int pronti = elenco.Count(a => a.Pronto);
            B("StartAll").Content = "Scarica tutti (" + pronti + ")";
            Mostra("StartAll", pronti > 1);
            B("StartButton").Content = (scelto.Google ? "Importa " : "Scarica ") + (pronti > 1 ? "solo questo" : "tutto");
            icona.Text = w.Title + (attivi ? ": " + pc + "%" : "");
            Salva();

            avvisati.RemoveWhere(a => w.IsVisible || !a.ServeAttenzione);
            if (w.IsVisible) return;
            foreach (var a in elenco) if (a.ServeAttenzione && avvisati.Add(a)) icona.ShowBalloonTip(10000, a.Nome, a.Riassunto, System.Windows.Forms.ToolTipIcon.Info);
        }

        // ------------------------------------------------------------ disegno dell'account scelto

        void Disegna()
        {
            var a = scelto;
            disegno = true;
            try
            {
                ricorda.IsChecked = a.Ricorda;
                Mostra("PageLogin", a.Passo == Passo.Accesso);
                Mostra("PageCode", a.Passo == Passo.Codice);
                Mostra("PageExport", a.Passo == Passo.Esportazione);
                Mostra("PageSummary", a.Passo == Passo.Riepilogo);
                Mostra("PageProgress", a.Passo == Passo.Download);
                DisegnaAccesso(a);
                DisegnaCodice(a);
                DisegnaEsportazione(a);
                DisegnaRiepilogo(a);
                DisegnaDownload(a);
                scena.Mostra(a, a != mostrato);
            }
            finally { disegno = false; }

            if (a == mostrato && a.Passo == passoMostrato) return;
            mostrato = a;
            passoMostrato = a.Passo;
            if (a.Passo == Passo.Accesso) { if (a.Email.Length > 0) password.Focus(); else email.Focus(); }
            if (a.Passo == Passo.Codice) codice.Focus();
        }

        void DisegnaAccesso(Account a)
        {
            bool attesa = a.AttesaAccesso != null;
            if (email.Text != a.Email) email.Text = a.Email;
            if (password.Password != a.Password) password.Password = a.Password;
            iCloud.IsChecked = !a.Google;
            google.IsChecked = a.Google;
            iCloud.IsEnabled = google.IsEnabled = !attesa;
            Mostra("PasswordPanel", !a.Google);
            B("LoginButton").Content = a.Google ? "Continua" : "Accedi";
            Testo("LoginPrivacy", a.Google
                ? "L'accesso a Google avviene solo nel tuo browser: qui non serve la password. Programma indipendente, non realizzato da Google."
                : "La password viene inviata soltanto ad Apple e non viene salvata su questo computer. Alla chiusura l'accesso viene cancellato, se non scegli di ricordare l'account. Programma indipendente, non realizzato da Apple.");
            email.IsEnabled = password.IsEnabled = B("LoginButton").IsEnabled = !attesa;
            Avviso("LoginBusy", a.AttesaAccesso);
            Testo("LoginError", a.ErroreAccesso);
            Mostra("LoginErrorBox", !attesa && a.ErroreAccesso != null);
            Mostra("LoginCopy", a.DettagliAccesso);
            Mostra("LoginCancel", attesa || elenco.Count > 1);
        }

        void DisegnaCodice(Account a)
        {
            bool attesa = a.AttesaCodice != null;
            if (codice.Text != a.Codice) codice.Text = a.Codice;
            Testo("CodeHint", a.IstruzioniCodice);
            Avviso("CodeError", a.ErroreCodice);
            Avviso("CodeBusy", a.AttesaCodice);
            codice.IsEnabled = B("CodeButton").IsEnabled = !attesa && !a.SoloScelta;
            F<UIElement>("SmsBox").IsEnabled = !attesa;
            Mostra("SmsBox", a.Telefoni.Count > 0);
            if (telefoniMostrati == a.Telefoni) return;
            telefoniMostrati = a.Telefoni;
            var numeri = F<StackPanel>("SmsList");
            numeri.Children.Clear();
            foreach (var t in a.Telefoni)
            {
                var tel = t;
                var b = new Button();
                b.Style = (Style)w.FindResource("Link");
                b.Content = "Invia un SMS al numero " + tel.Value;
                b.Click += delegate { a.InviaSms(tel); };
                numeri.Children.Add(b);
            }
        }

        void DisegnaEsportazione(Account a)
        {
            Testo("ExportAccount", a.Email);
            Testo("ExportFound", a.Zip.Count > 0 ? (a.Zip.Count == 1 ? "1 file: " : a.Zip.Count + " file: ") + string.Join(", ", a.Zip.Select(Path.GetFileName))
                : elenco.Count(x => x.Google) > 1 ? "Ci sono più account Google: scegli tu i file di questo."
                : "Nessuno, per ora. Puoi lasciare il programma in background: ti avviso quando li trovo.");
            Avviso("ExportError", a.ErroreEsportazione);
            B("UseZips").IsEnabled = a.Zip.Count > 0;
        }

        void DisegnaRiepilogo(Account a)
        {
            bool pronto = a.Totale >= 0;
            Testo("Account", a.Email);
            Testo("SummaryTitle", !pronto ? "Conto foto e video…" : a.Totale == 0 ? "Nessuna foto su iCloud" : a.Google ? "Pronto a importare" : "Pronto a scaricare");
            Testo("CountTotal", pronto ? Account.N(a.Totale) : "…");
            bool divisi = pronto && a.Video >= 0 && a.Video <= a.Totale;
            string ignoto = a.ConteggiChiusi ? "n.d." : "…";
            Testo("CountVideos", divisi ? Account.N(a.Video) : ignoto);
            Testo("CountPhotos", divisi ? Account.N(a.Totale - a.Video) : ignoto);
            if (destinazione.Text != a.Destinazione) destinazione.Text = a.Destinazione;
            ogniOra.IsChecked = a.OgniOra;
            Mostra("Watch", !a.Google);
            Mostra("ChangeZips", a.Google);
            Avviso("SummaryNote", a.Google ? a.NotaRiepilogo : null);
            Avviso("SummaryError", a.ErroreRiepilogo);
            B("StartButton").IsEnabled = a.Pronto;
        }

        void DisegnaDownload(Account a)
        {
            Testo("ProgressAccount", a.Email);
            Testo("ProgressTitle", a.Titolo);
            Testo("ProgressCount", Account.N(a.Contati));
            Testo("ProgressOf", "elementi controllati su " + Account.N(a.DaContare));
            Testo("ProgressFile", a.FileCorrente);
            Testo("ProgressSaved", "File salvati ora: " + Account.N(a.Salvati) + (a.Falliti > 0 ? "   Non riusciti: " + Account.N(a.Falliti) : ""));
            Avviso("ProgressNote", a.Nota);
            F<ProgressBar>("Bar").Value = a.Percento;
            Mostra("ProgressCopy", a.DettagliDownload);
            bool fermo = a.Esito == Esito.Fermo || a.Esito == Esito.Incompleto;
            bool googleFinito = a.Google && a.Esito == Esito.Finito;
            Mostra("ProgressLogout", fermo || googleFinito);
            B("MainAction").Content = fermo ? "Riprendi" : "Apri cartella";
            B("SideAction").Content = fermo ? "Cambia cartella" : googleFinito ? "Importa altri file" : a.Esito == Esito.Finito ? "Esci dall'account" : "Ferma";
            B("SideAction").IsEnabled = a.Esito != Esito.InFermata;
            B("MainAction").IsEnabled = !a.InAvvio;
        }

        // ------------------------------------------------------------ azioni

        async Task AzionePrimaria()
        {
            if (scelto.Esito == Esito.Fermo || scelto.Esito == Esito.Incompleto) { await scelto.Scarica(); return; }
            try { Process.Start("explorer.exe", Motore.Virgolette(scelto.Cartella)); } catch (Win32Exception) { }
        }

        void Apri(string indirizzo)
        {
            try { Process.Start(indirizzo); }
            catch (Win32Exception) { MessageBox.Show(w, "Non riesco ad aprire il browser. Vai su takeout.google.com.", w.Title); }
        }

        void ScegliZip()
        {
            var d = new Microsoft.Win32.OpenFileDialog { Title = "Tutti i file dell'esportazione di Google", Filter = "Esportazione di Google Takeout|*.zip", Multiselect = true };
            try { d.InitialDirectory = Takeout.CartellaDownload(); } catch (Exception) { } // si apre dove decide Windows
            if (d.ShowDialog(w) == true) scelto.ScegliZip(d.FileNames);
        }

        async Task AzioneSecondaria()
        {
            if (scelto.Esito == Esito.Fermo || scelto.Esito == Esito.Incompleto) scelto.CambiaCartella();
            else if (scelto.Esito == Esito.Finito && scelto.Google) scelto.CambiaZip();
            else if (scelto.Esito == Esito.Finito) await Togli(scelto);
            else await scelto.Ferma();
        }

        void PulisciCodice()
        {
            string cifre = new string(codice.Text.Where(x => x >= '0' && x <= '9').Take(6).ToArray());
            if (cifre != codice.Text) { codice.Text = cifre; codice.CaretIndex = cifre.Length; }
        }

        void InfoDestinazione()
        {
            string p = destinazione.Text.Trim();
            string info = "";
            try
            {
                if (p.Length > 2 && p[1] == ':')
                {
                    var d = new DriveInfo(p.Substring(0, 1));
                    info = d.IsReady
                        ? "Spazio libero su " + d.Name + " " + (d.AvailableFreeSpace / 1e9).ToString("N1", CultureInfo.GetCultureInfo("it-IT")) + " GB."
                        : "Il disco " + d.Name + " non è disponibile.";
                }
                if (Directory.Exists(p) && Directory.EnumerateFileSystemEntries(p).Any())
                    info += " La cartella contiene già dei file: quelli già scaricati vengono saltati.";
            }
            catch (Exception) { /* percorso ancora incompleto: lo verifica il pulsante Scarica */ }
            Testo("DestinationInfo", info);
        }

        void Sfoglia()
        {
            string inizio = destinazione.Text.Trim();
            try { while (!string.IsNullOrEmpty(inizio) && !Directory.Exists(inizio)) inizio = Path.GetDirectoryName(inizio); }
            catch (ArgumentException) { inizio = null; }
            string scelta = SceltaCartella.Mostra(new WindowInteropHelper(w).Handle, "Dove salvare le foto", inizio);
            if (scelta != null) destinazione.Text = scelta;
        }

        void CopiaRegistro()
        {
            try { Clipboard.SetText(scelto.Registro); } catch (ExternalException) { }
        }

        // ------------------------------------------------------------ chiusura e background

        void InChiusura(object s, CancelEventArgs e)
        {
            if (chiusura) return;
            e.Cancel = true;
            ChiediChiusura();
        }

        int InCorso() { return elenco.Count(a => a.Scaricando && !a.Completato); }

        void ChiediChiusura()
        {
            int n = InCorso();
            Testo("CloseText", (n == 0 ? "" : n == 1 ? "Un download è ancora in corso. " : n + " download sono ancora in corso. ") +
                "In background il programma continua a lavorare e resta tra le icone vicino all'orologio." +
                (n == 0 ? "" : " Se lo chiudi del tutto, potrai riprendere scegliendo le stesse cartelle."));
            Mostra("CloseOverlay", true);
            B("CloseHide").Focus();
        }

        void Nascondi()
        {
            Mostra("CloseOverlay", false);
            w.Hide();
            icona.ShowBalloonTip(5000, w.Title, "Continuo a lavorare qui. Fai doppio clic sull'icona per riaprirmi.", System.Windows.Forms.ToolTipIcon.Info);
        }

        public void Riapri()
        {
            if (chiusura) return;
            w.Show();
            if (w.WindowState == WindowState.Minimized) w.WindowState = WindowState.Normal;
            w.Activate();
        }

        /// <summary>Chiude i motori e cancella le sessioni Apple degli account non ricordati, poi esce.</summary>
        async Task Esci()
        {
            if (chiusura) return;
            Salva();
            chiusura = true;
            TieniSveglio(false);
            icona.Dispose();
            w.Hide();
            await Task.WhenAll(elenco.ToList().Select(a => a.Chiudi(a.DaRicordare == null)));
            await Task.Run(delegate { area.Elimina(); });
            Application.Current.Shutdown();
        }

        static void TieniSveglio(bool si) { SetThreadExecutionState(si ? 0x80000001 : 0x80000000); }
        [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint f);
    }
}
