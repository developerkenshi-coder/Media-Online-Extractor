using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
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
using Microsoft.Win32;

[assembly: AssemblyTitle("Media Online Extractor")]
[assembly: AssemblyProduct("Media Online Extractor")]
[assembly: AssemblyVersion("2.0.0.0")]
// mai una DLL dalla cartella dell'exe, che di solito è Download
[assembly: DefaultDllImportSearchPaths(DllImportSearchPath.System32)]

namespace MediaOnlineExtractor
{
    static class Programma
    {
        [STAThread]
        static void Main(string[] argomenti)
        {
            SetDefaultDllDirectories(0x800); // lo stesso per le librerie che caricano WPF e Windows Forms: solo System32
            Esegui(argomenti);
        }
        [DllImport("kernel32.dll")] static extern bool SetDefaultDllDirectories(uint dove);

        // a parte, così WPF si carica dopo la riga qui sopra
        [System.Runtime.CompilerServices.MethodImpl(System.Runtime.CompilerServices.MethodImplOptions.NoInlining)]
        static void Esegui(string[] argomenti)
        {
            bool prima;
            using (var mostra = new EventWaitHandle(false, EventResetMode.AutoReset, "Local\\" + AreaTemporanea.Prefisso + "mostra"))
            using (new Mutex(true, "Local\\" + AreaTemporanea.Prefisso + "istanza-unica", out prima))
            {
                bool nascosto = argomenti.Contains(Avvio.Nascosto);
                if (!prima)
                {
                    if (nascosto) return;
                    // già aperto, forse in background: gli chiede di mostrarsi e gli cede il primo piano
                    AllowSetForegroundWindow(-1);
                    mostra.Set();
                    return;
                }
                var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown }; // la finestra può restare nascosta
                var impostazioni = Memoria.LeggiImpostazioni();
                string lingua = impostazioni.Lingua;
#if PROVA
                if (lingua == "") lingua = Environment.GetEnvironmentVariable("FINTO_LINGUA") ?? "it"; // non quella del PC delle prove
#endif
                Testi.Imposta(lingua);
                Window w;
                using (var s = new StreamReader(Assembly.GetExecutingAssembly().GetManifestResourceStream("finestra.xaml")))
                    w = (Window)XamlReader.Parse(Testi.Finestra(s.ReadToEnd()));
                var finestra = new Finestra(w, impostazioni);
                ThreadPool.RegisterWaitForSingleObject(mostra, delegate { w.Dispatcher.BeginInvoke(new Action(finestra.Riapri)); }, null, -1, false);
#if PROVA
                FotoDiProva(w);
#endif
                if (nascosto) app.Run(); else app.Run(w);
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
        readonly CheckBox ricorda;
        readonly ComboBox controllo;
        readonly RadioButton iCloud, google;
        readonly System.Windows.Forms.NotifyIcon icona;
        readonly Dictionary<Account, string> avvisati = new Dictionary<Account, string>(); // l'ultima notizia già vista o segnalata
        readonly Impostazioni impostazioni;
        readonly DispatcherTimer dominio = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(800) };
        static readonly int[] Intervalli = { 0, 30, 60, 360, 1440 };

        Account scelto;
        Account mostrato;      // ultimo disegnato, per spostare il cursore solo quando cambia pagina
        Passo passoMostrato;
        bool disegno, chiusura;
        List<KeyValuePair<string, string>> telefoniMostrati;

        static string T(string testo) { return Testi.T(testo); }
        T F<T>(string nome) where T : class { return (T)w.FindName(nome); }
        Button B(string nome) { return F<Button>(nome); }
        void Testo(string nome, string testo) { F<TextBlock>(nome).Text = testo ?? ""; }
        void Mostra(string nome, bool si) { F<UIElement>(nome).Visibility = si ? Visibility.Visible : Visibility.Collapsed; }
        /// <summary>Testo che compare solo quando c'è qualcosa da dire.</summary>
        void Avviso(string nome, string testo) { Testo(nome, testo); Mostra(nome, testo != null); }

        public Finestra(Window finestra, Impostazioni scelte)
        {
            w = finestra;
            impostazioni = scelte;
            Tema.Applica(w, impostazioni.Tema);
            scena = new Scena(w);
            lista = F<ListBox>("Accounts");
            email = F<TextBox>("Email");
            password = F<PasswordBox>("Password");
            codice = F<TextBox>("Code");
            destinazione = F<TextBox>("Destination");
            controllo = F<ComboBox>("Watch");
            controllo.ItemsSource = new[] { T("Mai"), T("Ogni 30 minuti"), T("Ogni ora"), T("Ogni 6 ore"), T("Ogni giorno") };
            ricorda = F<CheckBox>("Remember");
            iCloud = F<RadioButton>("ServiceICloud");
            google = F<RadioButton>("ServiceGoogle");
            using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("icona.ico"))
                w.Icon = BitmapFrame.Create(s, BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
            using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("icona.ico"))
                icona = new System.Windows.Forms.NotifyIcon { Icon = new System.Drawing.Icon(s, System.Windows.Forms.SystemInformation.SmallIconSize), Text = w.Title };
            icona.ContextMenuStrip = new System.Windows.Forms.ContextMenuStrip();
            icona.ContextMenuStrip.Items.Add(T("Apri"), null, delegate { Riapri(); });
            icona.ContextMenuStrip.Items.Add(T("Chiudi del tutto"), null, async delegate { if (InCorso() > 0) { Riapri(); ChiediChiusura(); } else await Esci(); });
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
            B("PhoneButton").Click += delegate { AggiungiTelefono(); };
            B("PhoneCancel").Click += async delegate { await Togli(scelto); };

            email.TextChanged += delegate { if (disegno) return; scelto.ScriviEmail(email.Text); Disegna(); dominio.Stop(); dominio.Start(); };
            dominio.Tick += delegate { dominio.Stop(); RiconosciDominio(scelto); };
            password.PasswordChanged += delegate { if (!disegno) scelto.Password = password.Password; };
            codice.TextChanged += delegate { PulisciCodice(); if (!disegno) scelto.Codice = codice.Text; };
            destinazione.TextChanged += delegate { if (!disegno) { scelto.Destinazione = destinazione.Text; scelto.ErroreRiepilogo = null; Avviso("SummaryError", null); } InfoDestinazione(); };
            controllo.SelectionChanged += delegate { if (!disegno) { scelto.Minuti = Intervalli[controllo.SelectedIndex]; Salva(); } };
            // Checked e Unchecked, non Click: valgono anche per le tecnologie assistive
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
            PreparaOpzioni();
            PreparaImpostazioni();
            w.Closing += InChiusura;
            B("CloseHide").Click += delegate { Nascondi(); };
            B("CloseExit").Click += async delegate { await Esci(); };
            B("CloseCancel").Click += delegate { Mostra("CloseOverlay", false); };
            // spegnimento del PC: nessuna domanda e poco tempo
            Application.Current.SessionEnding += delegate
            {
                if (chiusura) return;
                Salva();
                chiusura = true;
                icona.Visible = false;
                Task.WaitAll(elenco.Select(a => Task.Run(new Action(a.ChiudiSubito))).ToArray(), 4000);
            };
            w.Loaded += delegate { email.Focus(); };
            UserPreferenceChangedEventHandler coloriCambiati = delegate { w.Dispatcher.BeginInvoke(new Action(delegate { if (!chiusura) Tema.Applica(w, impostazioni.Tema); })); };
            SystemEvents.UserPreferenceChanged += coloriCambiati;
            w.Dispatcher.ShutdownStarted += delegate { SystemEvents.UserPreferenceChanged -= coloriCambiati; };
            var cerca = new DispatcherTimer { Interval = TimeSpan.FromSeconds(3) };
            cerca.Tick += async delegate { await Task.WhenAll(elenco.ToList().Select(a => a.CercaZip())); };
            cerca.Tick += async delegate { await CercaTelefoni(); };
            cerca.Start();
            var novita = new DispatcherTimer { Interval = TimeSpan.FromHours(24) };
            novita.Tick += delegate { CercaAggiornamenti(); };
            novita.Start();
            CercaAggiornamenti();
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
            await Task.WhenAll(elenco.ToList().Select(a => a.Inizia()));
        }

        void Salva()
        {
            if (chiusura) return;
            Mostra("RememberError", !Memoria.Scrivi(elenco.Select(a => a.DaRicordare).Where(r => r != null).ToList()));
        }

        /// <summary>Per gli indirizzi aziendali il servizio si capisce da chi gestisce la posta del dominio.</summary>
        async void RiconosciDominio(Account a)
        {
            string indirizzo = a.Email;
            var m = Regex.Match(indirizzo, @"@([a-z0-9-]+(?:\.[a-z0-9-]+)+)\s*$", RegexOptions.IgnoreCase);
            if (!m.Success || a.ServizioScelto || a.Google) return;
            var s = await Task.Run(delegate { return Dominio.Riconosci(m.Groups[1].Value); });
            // nel frattempo può essere cambiato tutto
            if (s == null || chiusura || a.Email != indirizzo || a.ServizioScelto || a.Passo != Passo.Accesso || a.AttesaAccesso != null) return;
            a.Servizio = s.Value;
            if (a == scelto) Disegna();
        }

        async void CercaAggiornamenti()
        {
            string nuova = await Task.Run(delegate { return Aggiornamenti.Cerca(); });
            if (nuova == null || chiusura) return;
            B("UpdateLink").Content = T("Nuova versione ") + nuova + T(": scaricala");
            Mostra("UpdateLink", true);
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
            if (Vuoto() == null) return;
            email.Focus();
            Generale();
        }

        /// <summary>Seleziona il modulo vuoto, uno solo alla volta. Null se l'elenco è pieno.</summary>
        Account Vuoto()
        {
            var vuoto = elenco.FirstOrDefault(a => a.Passo == Passo.Accesso && a.AttesaAccesso == null && a.Email.Trim().Length == 0);
            if (vuoto == null)
            {
                int n = Enumerable.Range(1, MassimoAccount).FirstOrDefault(i => elenco.All(a => a.Numero != i));
                if (n == 0) return null;
                vuoto = Nuovo(n);
            }
            Seleziona(vuoto);
            return vuoto;
        }

        void Seleziona(Account a)
        {
            lista.SelectedItem = a;
            lista.ScrollIntoView(a);
        }

        void AggiungiTelefono()
        {
            var inAttesa = elenco.FirstOrDefault(a => a.DaTelefono && a.Passo == Passo.Esportazione);
            if (inAttesa != null) { Seleziona(inAttesa); return; }
            var nuovo = Vuoto();
            if (nuovo != null) nuovo.AspettaTelefono();
        }

        bool cercaTelefoni;

        async Task CercaTelefoni()
        {
            if (cercaTelefoni || !elenco.Any(a => a.DaTelefono && a.Passo == Passo.Esportazione)) return;
            cercaTelefoni = true;
            var inUso = elenco.Where(a => a.DaTelefono && a.Passo != Passo.Esportazione).Select(a => a.IdTelefono).ToList();
            var trovati = new List<Dispositivo>();
            string problema = null;
            try { trovati = await Task.Run(delegate { return Telefono.Cerca(inUso); }); }
            catch (Exception) { problema = T("Windows non riesce a leggere i telefoni. Nelle edizioni N va installato il Media Feature Pack."); }
            cercaTelefoni = false;
            if (chiusura) return;
            await Task.WhenAll(elenco.ToList().Select(a => a.TelefoniTrovati(trovati, problema)));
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
            avvisati.Remove(a);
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
            Avviso("Overall", dl.Count < 2 ? null : T("In tutto ") + pc + "%, " + Account.N((int)fatti) + T(" di ") + Account.N((int)tutti));
            w.TaskbarItemInfo.ProgressState = dl.Count == 0 ? TaskbarItemProgressState.None : attivi || finiti ? TaskbarItemProgressState.Normal : TaskbarItemProgressState.Paused;
            w.TaskbarItemInfo.ProgressValue = pc / 100.0;
            B("AddButton").IsEnabled = B("PhoneButton").IsEnabled = elenco.Count < MassimoAccount;
            TieniSveglio(attivi);
            int pronti = elenco.Count(a => a.Pronto);
            B("StartAll").Content = T("Scarica tutti (") + pronti + ")";
            Mostra("StartAll", pronti > 1);
            B("StartButton").Content = pronti > 1 ? (scelto.DaImportare ? T("Importa ") : T("Scarica ")) + T("solo questo") : scelto.DaImportare ? T("Importa ") + T("tutto") : Filtrato(scelto) || !scelto.Scelte.TuttaLaLibreria ? T("Scarica") : T("Scarica tutto");
            icona.Text = w.Title + (attivi ? ": " + pc + "%" : "");
            Salva();

            foreach (var a in elenco)
            {
                string notizia = a.Notizia, vista;
                // durante un controllo periodico la notizia manca solo per un momento: non va ripetuta
                if (notizia == null) { if (!a.Scaricando) avvisati.Remove(a); continue; }
                if (avvisati.TryGetValue(a, out vista) && vista == notizia) continue;
                avvisati[a] = notizia;
                if (!w.IsVisible) icona.ShowBalloonTip(10000, a.Nome, notizia, System.Windows.Forms.ToolTipIcon.Info);
            }
        }

        // ------------------------------------------------------------ disegno dell'account scelto

        void Disegna()
        {
            var a = scelto;
            disegno = true;
            try
            {
                ricorda.IsChecked = a.Ricorda;
                ricorda.Content = a.DaTelefono ? T("Ricorda questo telefono") : T("Ricorda questo account");
                B("SummaryLogout").Content = B("ProgressLogout").Content = a.DaTelefono ? T("Togli dall'elenco") : T("Esci dall'account");
                Mostra("PageLogin", a.Passo == Passo.Accesso);
                Mostra("PageCode", a.Passo == Passo.Codice);
                Mostra("PageExport", a.Passo == Passo.Esportazione && a.Google);
                Mostra("PagePhone", a.Passo == Passo.Esportazione && a.DaTelefono);
                Mostra("PageSummary", a.Passo == Passo.Riepilogo);
                Mostra("PageProgress", a.Passo == Passo.Download);
                DisegnaAccesso(a);
                DisegnaCodice(a);
                DisegnaEsportazione(a);
                DisegnaTelefono(a);
                DisegnaRiepilogo(a);
                DisegnaDownload(a);
                scena.Mostra(a, a != mostrato);
            }
            finally { disegno = false; }
            if (inOpzioni != null) AggiornaOpzioni();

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
            B("LoginButton").Content = a.Google ? T("Continua") : T("Accedi");
            Testo("LoginPrivacy", a.Google
                ? T("L'accesso a Google avviene solo nel tuo browser: qui non serve la password. Programma indipendente, non realizzato da Google.")
                : T("La password viene inviata soltanto ad Apple e non viene salvata su questo computer. Alla chiusura l'accesso viene cancellato, se non scegli di ricordare l'account. Programma indipendente, non realizzato da Apple."));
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
                b.Content = T("Invia un SMS al numero ") + tel.Value;
                b.Click += delegate { a.InviaSms(tel); };
                numeri.Children.Add(b);
            }
        }

        void DisegnaEsportazione(Account a)
        {
            Testo("ExportAccount", a.Email);
            Testo("ExportFound", a.Zip.Count > 0 ? (a.Zip.Count == 1 ? T("1 file: ") : a.Zip.Count + T(" file: ")) + string.Join(", ", a.Zip.Select(Path.GetFileName))
                : elenco.Count(x => x.Google) > 1 ? T("Ci sono più account Google: scegli tu i file di questo.")
                : T("Nessuno, per ora. Puoi lasciare il programma in background: ti avviso quando li trovo."));
            Avviso("ExportError", a.ErroreEsportazione);
            B("UseZips").IsEnabled = a.Zip.Count > 0;
        }

        List<Dispositivo> dispositiviMostrati;

        void DisegnaTelefono(Account a)
        {
            Testo("PhoneFound", a.StatoTelefono ?? T("Cerco il telefono…"));
            Avviso("PhoneError", a.ErroreEsportazione);
            B("PhoneCancel").Content = a.IdTelefono == null ? T("Annulla") : T("Togli dall'elenco");
            if (dispositiviMostrati == a.TelefoniLiberi) return;
            dispositiviMostrati = a.TelefoniLiberi;
            var pulsanti = F<StackPanel>("PhoneList");
            pulsanti.Children.Clear();
            foreach (var d in a.TelefoniLiberi)
            {
                var telefono = d;
                var b = new Button { Style = (Style)w.FindResource("Primary"), Margin = new Thickness(0, 10, 0, 0), Content = new TextBlock { Text = T("Importa da ") + d.Nome, TextTrimming = TextTrimming.CharacterEllipsis } };
                System.Windows.Automation.AutomationProperties.SetName(b, T("Importa da ") + d.Nome);
                b.Click += async delegate
                {
                    var riga = a;
                    // la riga di un telefono ricordato resta sua
                    if (a.IdTelefono != null && a.IdTelefono != telefono.Id && a.Email != telefono.Nome)
                    {
                        riga = Vuoto();
                        if (riga == null) return;
                        riga.AspettaTelefono();
                    }
                    await riga.UsaTelefono(telefono);
                };
                pulsanti.Children.Add(b);
            }
        }

        void DisegnaRiepilogo(Account a)
        {
            bool pronto = a.Totale >= 0;
            Testo("Account", a.Email);
            Testo("SummaryTitle", !pronto ? T("Conto foto e video…") : a.Totale == 0 ? T("Nessuna foto su iCloud") : a.DaImportare ? T("Pronto a importare") : T("Pronto a scaricare"));
            Testo("CountTotal", pronto ? Account.N(a.Totale) : "…");
            bool divisi = pronto && a.Video >= 0 && a.Video <= a.Totale;
            string ignoto = a.ConteggiChiusi ? T("n.d.") : "…";
            Testo("CountVideos", divisi ? Account.N(a.Video) : ignoto);
            Testo("CountPhotos", divisi ? Account.N(a.Totale - a.Video) : ignoto);
            if (destinazione.Text != a.Destinazione) destinazione.Text = a.Destinazione;
            controllo.SelectedIndex = Math.Max(0, Array.IndexOf(Intervalli, a.Minuti));
            Mostra("WatchBox", !a.DaImportare);
            Mostra("OptionsBox", !a.DaTelefono);
            Testo("OptionsSummary", RiassuntoScelte(a));
            Mostra("ChangeZips", a.Google);
            Avviso("SummaryNote", a.NotaRiepilogo ?? (Filtrato(a) ? T("I numeri qui sopra non tengono conto di tipo e date: scarico solo quello che corrisponde.") : null));
            Avviso("SummaryError", a.ErroreRiepilogo);
            B("StartButton").IsEnabled = a.Pronto;
        }

        void DisegnaDownload(Account a)
        {
            Testo("ProgressAccount", a.Email);
            Testo("ProgressTitle", a.Titolo);
            Testo("ProgressCount", Account.N(a.Contati));
            Testo("ProgressOf", T("elementi controllati su ") + Account.N(a.DaContare));
            Testo("ProgressFile", a.FileCorrente);
            Testo("ProgressSaved", T("File salvati ora: ") + Account.N(a.Salvati) + (a.Falliti > 0 ? T("   Non riusciti: ") + Account.N(a.Falliti) : ""));
            Avviso("ProgressNote", a.Nota);
            F<ProgressBar>("Bar").Value = a.Percento;
            Mostra("ProgressCopy", a.DettagliDownload);
            bool fermo = a.Esito == Esito.Fermo || a.Esito == Esito.Incompleto;
            bool importato = a.DaImportare && a.Esito == Esito.Finito;
            Mostra("ProgressLogout", fermo || importato);
            B("MainAction").Content = fermo ? T("Riprendi") : T("Apri cartella");
            B("SideAction").Content = fermo ? T("Cambia cartella") : importato ? a.Google ? T("Importa altri file") : T("Importa di nuovo") : a.Esito == Esito.Finito ? T("Esci dall'account") : T("Ferma");
            B("SideAction").IsEnabled = a.Esito != Esito.InFermata;
            B("MainAction").IsEnabled = !a.InAvvio;
        }

        // ------------------------------------------------------------ opzioni dell'account

        Account inOpzioni;
        readonly HashSet<string> fonti = new HashSet<string>();
        List<string> fontiMostrate;

        static bool Filtrato(Account a) { return !a.DaImportare && (a.Scelte.Tipo != Tipo.Tutto || a.Scelte.Dal != null || a.Scelte.Al != null); }

        static string Giorno(string iso) { return iso == null ? "" : DateTime.ParseExact(iso, "yyyy-MM-dd", null).ToString("d", Testi.Cultura); }

        static string RiassuntoScelte(Account a)
        {
            var s = a.Scelte;
            if (a.DaImportare) return s.Automatico ? T("Importo da solo le nuove esportazioni") : "";
            var parti = new List<string> { new[] { T("Foto e video"), T("Solo foto"), T("Solo video") }[(int)s.Tipo] };
            if (s.Dal != null) parti.Add(T("dal ") + Giorno(s.Dal));
            if (s.Al != null) parti.Add(T("al ") + Giorno(s.Al));
            if (!s.TuttaLaLibreria) parti.AddRange(s.Fonti.Select(f => NomeFonte(a, f)));
            return string.Join(", ", parti);
        }

        static string NomeFonte(Account a, string f)
        {
            if (f == "") return T("Tutta la libreria personale");
            if (f.StartsWith(Scelte.Libreria))
            {
                int i = a.Librerie == null || a.Librerie.Count < 2 ? -1 : a.Librerie.IndexOf(f.Substring(Scelte.Libreria.Length));
                return T("Libreria condivisa") + (i < 0 ? "" : " " + (i + 1));
            }
            string nome = f.Substring(Scelte.Album.Length);
            switch (nome) // le cartelle di Apple, che icloudpd chiama in inglese
            {
                case "Videos": nome = T("Video"); break;
                case "Favorites": nome = T("Preferiti"); break;
                case "Screenshots": nome = T("Schermate"); break;
                case "Panoramas": nome = T("Panoramiche"); break;
                case "Bursts": nome = T("Sequenze"); break;
                case "Slo-mo": nome = T("Rallentatore"); break;
                case "Hidden": nome = T("Nascosti"); break;
            }
            return T("Album ") + nome;
        }

        void PreparaOpzioni()
        {
            F<ComboBox>("OptType").ItemsSource = new[] { T("Foto e video"), T("Solo foto"), T("Solo video") };
            B("OptionsButton").Click += async delegate { await ApriOpzioni(); };
            B("OptOk").Click += delegate { Applica(); };
            B("OptCancel").Click += delegate { ChiudiOpzioni(null); };
        }

        async Task ApriOpzioni()
        {
            var a = inOpzioni = scelto;
            fonti.Clear();
            fonti.UnionWith(a.Scelte.Fonti);
            fontiMostrate = null;
            F<ComboBox>("OptType").SelectedIndex = (int)a.Scelte.Tipo;
            F<TextBox>("OptFrom").Text = Giorno(a.Scelte.Dal);
            F<TextBox>("OptTo").Text = Giorno(a.Scelte.Al);
            Testo("OptDateHint", T("Facoltativi. Scrivi le date così: ") + DateTime.Today.ToString("d", Testi.Cultura));
            Testo("OptCompleteText", a.Google ? T("Scrivi data, posizione e descrizione nelle foto JPEG che non le hanno") : T("Scrivi la data di scatto nelle foto JPEG che non l'hanno"));
            F<CheckBox>("OptComplete").IsChecked = a.Scelte.Completa;
            F<CheckBox>("OptAuto").IsChecked = a.Scelte.Automatico;
            Avviso("OptError", null);
            Mostra("OptICloud", !a.Google);
            Mostra("OptAuto", a.Google);
            Mostra("OptionsOverlay", true);
            AggiornaOpzioni();
            if (a.Google) F<CheckBox>("OptAuto").Focus(); else F<ComboBox>("OptType").Focus();
            await a.LeggiElenchi();
        }

        void AggiornaOpzioni()
        {
            var a = inOpzioni;
            if (a != scelto || a.Passo != Passo.Riepilogo) { inOpzioni = null; Mostra("OptionsOverlay", false); return; } // sessione scaduta nel frattempo
            Testo("OptBusy", a.LetturaElenchi ? T("Leggo librerie condivise e album…") : a.ErroreElenchi);
            var tutte = new List<string> { "" };
            tutte.AddRange((a.Librerie ?? new List<string>()).Select(l => Scelte.Libreria + l));
            tutte.AddRange((a.Album ?? new List<string>()).Select(l => Scelte.Album + l));
            tutte.AddRange(a.Scelte.Fonti.Except(tutte).ToList()); // scelte in passato e non più presenti, per poterle togliere
            if (fontiMostrate != null && fontiMostrate.SequenceEqual(tutte)) return;
            fontiMostrate = tutte;
            var lista = F<StackPanel>("OptSources");
            lista.Children.Clear();
            foreach (var f in tutte)
            {
                string fonte = f;
                var c = new CheckBox { Content = new TextBlock { Text = NomeFonte(a, f), TextTrimming = TextTrimming.CharacterEllipsis }, IsChecked = fonti.Contains(f), Margin = new Thickness(0, 4, 0, 4) };
                System.Windows.Automation.AutomationProperties.SetName(c, NomeFonte(a, f));
                c.Checked += delegate { fonti.Add(fonte); };
                c.Unchecked += delegate { fonti.Remove(fonte); };
                lista.Children.Add(c);
            }
        }

        /// <summary>False se la data non si capisce; un campo vuoto vale nessun limite.</summary>
        static bool Data(string testo, out string iso)
        {
            iso = null;
            if (testo.Trim().Length == 0) return true;
            DateTime d;
            if (!DateTime.TryParse(testo, Testi.Cultura, System.Globalization.DateTimeStyles.None, out d)) return false;
            iso = d.ToString("yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture);
            return true;
        }

        void Applica()
        {
            var n = inOpzioni.Scelte.Copia();
            n.Completa = F<CheckBox>("OptComplete").IsChecked == true;
            n.Automatico = F<CheckBox>("OptAuto").IsChecked == true;
            if (!inOpzioni.Google)
            {
                n.Tipo = (Tipo)F<ComboBox>("OptType").SelectedIndex;
                n.Fonti = fontiMostrate.Where(fonti.Contains).ToList();
                string errore = !Data(F<TextBox>("OptFrom").Text, out n.Dal) | !Data(F<TextBox>("OptTo").Text, out n.Al) ? T("Scrivi le date così: ") + DateTime.Today.ToString("d", Testi.Cultura)
                    : n.Dal != null && n.Al != null && string.CompareOrdinal(n.Dal, n.Al) > 0 ? T("La prima data viene dopo la seconda.")
                    : n.Fonti.Count == 0 ? T("Scegli da dove scaricare.") : null;
                Avviso("OptError", errore);
                if (errore != null) return;
            }
            ChiudiOpzioni(n);
        }

        async void ChiudiOpzioni(Scelte nuove)
        {
            var a = inOpzioni;
            inOpzioni = null;
            Mostra("OptionsOverlay", false);
            B("OptionsButton").Focus();
            await a.Scegli(nuove);
            Generale();
        }

        // ------------------------------------------------------------ impostazioni del programma

        void PreparaImpostazioni()
        {
            var temi = new List<string> { "", "chiaro", "scuro" };
            var lingue = new List<string> { "", "it", "en" };
            var tema = F<ComboBox>("SetTheme");
            var lingua = F<ComboBox>("SetLanguage");
            var avvio = F<CheckBox>("SetStartup");
            tema.ItemsSource = new[] { T("Come Windows"), T("Chiaro"), T("Scuro") };
            lingua.ItemsSource = new[] { T("Come Windows"), "Italiano", "English" };
            tema.SelectedIndex = Math.Max(0, temi.IndexOf(impostazioni.Tema));
            lingua.SelectedIndex = Math.Max(0, lingue.IndexOf(impostazioni.Lingua));
            tema.SelectionChanged += delegate
            {
                impostazioni.Tema = temi[tema.SelectedIndex];
                Memoria.Scrivi(impostazioni);
                Tema.Applica(w, impostazioni.Tema);
            };
            lingua.SelectionChanged += delegate
            {
                impostazioni.Lingua = lingue[lingua.SelectedIndex];
                Memoria.Scrivi(impostazioni);
                Mostra("SetLanguageNote", true);
            };
            Avvio.Aggiorna();
            avvio.IsChecked = Avvio.Attivo;
            RoutedEventHandler conWindows = delegate { Avvio.Attivo = avvio.IsChecked == true; };
            avvio.Checked += conWindows;
            avvio.Unchecked += conWindows;
            Testo("SetVersion", T("Versione ") + Aggiornamenti.Attuale.ToString(3));
            B("SettingsButton").Click += delegate
            {
                B("SetLog").IsEnabled = File.Exists(Registro.Percorso);
                Mostra("SettingsOverlay", true);
                avvio.Focus();
            };
            B("SetLog").Click += delegate { try { Process.Start(Registro.Percorso); } catch (Win32Exception) { } };
            RoutedEventHandler dona = delegate { Apri("https://ko-fi.com/kenshi1299"); };
            B("SetDonate").Click += dona;
            B("KofiButton").Click += dona;
            B("SetClose").Click += delegate { Mostra("SettingsOverlay", false); B("SettingsButton").Focus(); };
            B("UpdateLink").Click += delegate { Apri(Aggiornamenti.Pagina); };
        }

        // ------------------------------------------------------------ azioni

        async Task AzionePrimaria()
        {
            if (scelto.Esito == Esito.Fermo || scelto.Esito == Esito.Incompleto) { await scelto.Scarica(); return; }
            try { Process.Start(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe"), Motore.Virgolette(scelto.Cartella)); } catch (Win32Exception) { }
        }

        void Apri(string indirizzo)
        {
            try { Process.Start(indirizzo); }
            catch (Win32Exception) { MessageBox.Show(w, T("Non riesco ad aprire il browser. Vai su ") + indirizzo, w.Title); }
        }

        void ScegliZip()
        {
            var d = new Microsoft.Win32.OpenFileDialog { Title = T("Tutti i file dell'esportazione di Google"), Filter = T("Esportazione di Google Takeout") + "|*.zip", Multiselect = true };
            try { d.InitialDirectory = Takeout.CartellaDownload(); } catch (Exception) { } // si apre dove decide Windows
            if (d.ShowDialog(w) == true) scelto.ScegliZip(d.FileNames);
        }

        async Task AzioneSecondaria()
        {
            if (scelto.Esito == Esito.Fermo || scelto.Esito == Esito.Incompleto) scelto.CambiaCartella();
            else if (scelto.Esito == Esito.Finito && scelto.DaImportare) scelto.CambiaZip();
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
                        ? T("Spazio libero su ") + d.Name + " " + (d.AvailableFreeSpace / 1e9).ToString("N1", Testi.Cultura) + " GB."
                        : T("Il disco ") + d.Name + T(" non è disponibile.");
                }
                if (Directory.Exists(p) && Directory.EnumerateFileSystemEntries(p).Any())
                    info += T(" La cartella contiene già dei file: quelli già scaricati vengono saltati.");
            }
            catch (Exception) { /* percorso ancora incompleto: lo verifica il pulsante Scarica */ }
            Testo("DestinationInfo", info);
        }

        void Sfoglia()
        {
            string inizio = destinazione.Text.Trim();
            try { while (!string.IsNullOrEmpty(inizio) && !Directory.Exists(inizio)) inizio = Path.GetDirectoryName(inizio); }
            catch (ArgumentException) { inizio = null; }
            string scelta = SceltaCartella.Mostra(new WindowInteropHelper(w).Handle, T("Dove salvare le foto"), inizio);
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
            if (inOpzioni != null) ChiudiOpzioni(null);
            Mostra("SettingsOverlay", false);
            int n = InCorso();
            Testo("CloseText", (n == 0 ? "" : n == 1 ? T("Un download è ancora in corso. ") : n + T(" download sono ancora in corso. ")) +
                T("In background il programma continua a lavorare e resta tra le icone vicino all'orologio.") +
                (n == 0 ? "" : T(" Se lo chiudi del tutto, gli account ricordati riprendono da soli alla prossima apertura; per gli altri scegli le stesse cartelle.")));
            Mostra("CloseOverlay", true);
            B("CloseHide").Focus();
        }

        void Nascondi()
        {
            Mostra("CloseOverlay", false);
            w.Hide();
            icona.ShowBalloonTip(5000, w.Title, T("Continuo a lavorare qui. Fai doppio clic sull'icona per riaprirmi."), System.Windows.Forms.ToolTipIcon.Info);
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
