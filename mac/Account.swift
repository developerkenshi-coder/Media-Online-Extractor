import Foundation

enum Passo { case accesso, codice, esportazione, riepilogo, download }
enum Esito { case attivo, inFermata, fermo, incompleto, finito }

/// Un account iCloud (motore icloudpd) o Google (esportazione di Takeout), oppure un telefono, con la sua cartella.
/// Non conosce la finestra: espone solo lo stato da mostrare. Vive sul thread principale.
@MainActor final class Account: ObservableObject, Identifiable {
    private static let rxTotale = Rx(#"Downloading (\d+|the first) \S+ (?:photo|video)"#)
    private static let rxTelefono = Rx(#"^\s+([a-z0-9]): (.+)$"#)
    private static let rxSalvato = Rx(#" INFO\s+Downloaded (.+)$"#)
    private static let rxDifferenza = Rx(#"iCloud counts (\d+) items in .+? but listed (\d+)"#)
    private static let rxFallito = Rx("retried on the next run|resumed on the next run|downloaded again on the next run|Could not find URL to download|Could not connect to iCloud to download|"
        + "Connection lost while downloading|IOError while writing file|Could not download .* Please try again later|size does not exist for|Could not create folder")
    private static let rxDiscoPieno = Rx(#"No space left|Errno 28\b"#)
    private static let rxData = Rx(#"^\d{4}-\d\d-\d\d "#)

    struct NumeroSms: Identifiable, Equatable { let id: String, numero: String }
    private enum Elenco { case no, librerie, album }

    let numero: Int
    private let sessioni: Sessioni
    private let altri: (Account) -> [Account]

    private var motore: Motore?
    private var giro = 0 // cambia a ogni chiusura del motore: chi aspettava sa di essere stato superato
    private var spegnimento: Task<Void, Never>?
    private var letto: Importatore?, importatore: Importatore? // l'elenco pronto da importare; l'importazione in corso
    private var importazioneFinita = true
    private var timer: Timer?
    private var registro: [String] = []
    private var telefoniLetti: [NumeroSms] = []
    private var perDownload = false, codiceErrato = false, interrotto = false, chiuso = false, interrottoDaUtente = false
    @Published private var elenco = Elenco.no // che cosa si sta elencando, al posto dei conteggi
    private var elencati: [String] = []
    private var fase = 0, prima = 0, totaleFase = 0 // un passaggio ha una fase per ogni fonte; "prima" conta gli elementi di quelle già finite
    private var riprendi = false // da continuare appena l'account è pronto
    private var gestiti: Set<String> = [] // esportazioni già importate da sole
    private var spazioAccettato: String?
    private var dimenticato = false // chiuso senza conservare la sessione
    private var ultimoErrore = ""
    private var inviiPassword = 0, nonElencati = 0
    private var byteDaCopiare: Int64 = 0
    private var telefono: Dispositivo?

    // ---- stato mostrato dalla finestra ----
    @Published private(set) var passo = Passo.accesso
    @Published var servizio = Servizio.icloud
    /// L'utente ha scelto il servizio a mano: l'indirizzo non lo cambia più.
    var servizioScelto = false
    @Published var ricorda = false
    /// L'email con cui l'accesso è riuscito; nil se non è mai riuscito.
    private(set) var emailCollegata: String?
    @Published var email = ""
    @Published var password = ""
    @Published private(set) var attesaAccesso: String?
    @Published var erroreAccesso: String?
    @Published private(set) var dettagliAccesso = false
    @Published var codice = ""
    @Published private(set) var istruzioniCodice = ""
    @Published private(set) var erroreCodice: String?
    @Published private(set) var attesaCodice: String?
    private var smsScelto = ""
    @Published private(set) var soloScelta = false
    @Published private(set) var telefoni: [NumeroSms] = []
    @Published private(set) var file: [String] = []
    private(set) var fileScelti = false
    @Published private(set) var erroreEsportazione: String?
    /// Il telefono di questa riga; nil finché non ne è stato scelto uno.
    @Published private(set) var idTelefono: String?
    @Published private(set) var statoTelefono: String?
    /// Telefoni pronti che nessun'altra riga usa.
    @Published private(set) var telefoniLiberi: [Dispositivo] = []
    @Published private(set) var notaRiepilogo: String?
    @Published private(set) var totale = -1
    @Published private(set) var video = -1
    @Published private(set) var conteggiChiusi = false
    @Published private(set) var inAvvio = false
    /// Ogni quanti minuti cercare foto nuove; 0 mai.
    @Published var minuti = 0
    @Published private(set) var scelte = Scelte()
    /// L'account usa la Protezione avanzata dei dati: il consenso si dà su un dispositivo Apple.
    private var adp = false
    /// Nil finché non sono stati letti.
    @Published private(set) var librerie: [String]?
    @Published private(set) var album: [String]?
    @Published private(set) var erroreElenchi: String?
    @Published var destinazione = "" { didSet { if destinazione != oldValue { erroreRiepilogo = nil } } }
    @Published private(set) var erroreRiepilogo: String?
    @Published private(set) var esito = Esito.attivo
    @Published private(set) var titolo = ""
    @Published private(set) var nota: String?
    @Published private(set) var fileCorrente = ""
    @Published private(set) var cartella = ""
    @Published private(set) var contati = 0
    @Published private(set) var daContare = 0
    @Published private(set) var salvati = 0
    @Published private(set) var falliti = 0
    @Published private(set) var completato = false
    @Published private(set) var dettagliDownload = false
    /// Il prossimo controllo periodico; nil se non si sta aspettando.
    private(set) var prossimo: Date?

    init(_ n: Int, _ s: Sessioni, altri a: @escaping (Account) -> [Account]) { numero = n; sessioni = s; altri = a }

    /// Esegue fuori dal thread principale.
    private static func fuori<V: Sendable>(_ f: @escaping @Sendable () throws -> V) async rethrows -> V {
        let r: Result<V, Error> = await withCheckedContinuation { c in DispatchQueue.global(qos: .userInitiated).async { c.resume(returning: Result(catching: f)) } }
        switch r { case .success(let v): return v; case .failure(let e): try { throw e }() }
        fatalError()
    }

    // MARK: riga nell'elenco degli account

    func scriviEmail(_ testo: String) {
        email = testo
        if !servizioScelto { servizio = Self.riconosci(testo) }
    }

    /// Dall'indirizzo si riconosce solo Gmail. Un account Apple può avere qualunque indirizzo, anche Gmail,
    /// e un dominio aziendale può essere di Google: per questo la scelta resta modificabile.
    static func riconosci(_ email: String) -> Servizio {
        email.trimmingCharacters(in: .whitespaces).lowercased().corrisponde(#"@(gmail|googlemail)\.com$"#) ? .google : .icloud
    }

    var google: Bool { servizio == .google }
    var daTelefono: Bool { servizio == .telefono }
    /// Foto già su questo computer o collegate a lui: niente motore, filtri e controlli periodici.
    var daImportare: Bool { servizio != .icloud }

    /// Nil se l'account non va conservato.
    var daRicordare: Ricordo? {
        guard ricorda, let emailCollegata else { return nil }
        let daRiprendere = riprendi || (passo == .download && (esito == .attivo || (esito == .fermo && !interrottoDaUtente)))
        return Ricordo(numero: numero, email: emailCollegata, servizio: servizio, destinazione: destinazione, minuti: minuti, scelte: scelte, adp: adp,
                       riprendi: daRiprendere, file: daRiprendere && google ? file : nil, idTelefono: idTelefono)
    }

    func carica(_ r: Ricordo) {
        email = r.email
        emailCollegata = r.email
        servizio = r.servizio
        servizioScelto = true
        ricorda = true
        destinazione = r.destinazione
        minuti = r.minuti
        scelte = r.scelte
        if scelte.fonti.isEmpty { scelte.fonti = [""] }
        adp = r.adp
        riprendi = r.riprendi
        idTelefono = r.idTelefono
        guard daImportare else { return }
        passo = .esportazione
        if riprendi, let f = r.file { file = f; fileScelti = true }
    }

    /// Alla riapertura: ricollega l'account e continua il download che era in corso.
    func inizia() async {
        if daTelefono { return } // ci pensa telefoniTrovati, appena è collegato
        if !google { await accedi(); return }
        if !riprendi || file.isEmpty { riprendi = false; return }
        await usaFile()
        await continua()
    }

    private func continua() async {
        guard riprendi, pronto else { return }
        riprendi = false
        await scarica()
    }

    /// Quello che merita un avviso quando la finestra è nascosta; nil se non c'è nulla di nuovo da dire.
    var notizia: String? { serveAttenzione ? riassunto : passo == .download && completato ? T("Completato. File salvati: ") + N(salvati) : nil }

    private var emailPulita: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }
    var nome: String { !emailPulita.isEmpty ? emailPulita : daTelefono ? T("Telefono") : T("Nuovo account") }
    var rigaElenco: String { (emailPulita.isEmpty ? "" : google ? "Google · " : daTelefono ? T("Telefono · ") : "iCloud · ") + riassunto }

    var riassunto: String {
        switch passo {
        case .accesso: return attesaAccesso != nil ? T("Accesso in corso") : erroreAccesso != nil ? T("Accesso non riuscito") : T("Da collegare")
        case .codice: return attesaCodice != nil ? T("Verifica del codice") : T("Serve il codice")
        case .esportazione:
            if daTelefono { return erroreEsportazione != nil ? T("Telefono non leggibile") : T("In attesa del telefono") }
            return erroreEsportazione != nil ? T("File non leggibili") : !file.isEmpty ? T("File trovati: ") + N(file.count) : T("In attesa dei file")
        case .riepilogo: return totale < 0 ? T("Conto foto e video") : totale == 0 ? T("Nessuna foto") : T("Pronto: ") + N(totale) + T(" elementi")
        case .download:
            if esito == .finito { return T("Completato") }
            if esito == .incompleto { return T("File mancanti: ") + N(falliti) }
            if esito == .fermo { return T("Fermo al ") + "\(percento)%" }
            if completato && falliti == 0 { return T("Completato, continuo a controllare") }
            return contati == 0 ? T("Preparo il download") : "\(percento)%, " + N(contati) + T(" di ") + N(daContare)
        }
    }

    var serveAttenzione: Bool {
        switch passo {
        case .codice: return attesaCodice == nil
        case .accesso: return erroreAccesso != nil
        case .esportazione: return !file.isEmpty
        case .riepilogo: return erroreRiepilogo != nil
        case .download: return esito == .incompleto || (esito == .fermo && !interrottoDaUtente)
        }
    }

    var percento: Int {
        if completato && falliti == 0 { return 100 }
        return daContare <= 0 ? 0 : min(99, 100 * contati / daContare) // 100% solo a lavoro finito davvero
    }

    var scaricando: Bool { passo == .download && (esito == .attivo || esito == .inFermata) }
    var pronto: Bool { passo == .riepilogo && totale > 0 && !inAvvio }
    var letturaElenchi: Bool { elenco != .no }

    // MARK: accesso

    func accedi() async {
        guard attesaAccesso == nil else { return }
        let e = emailPulita
        if !e.corrisponde(#"^[^\s@]+@[^\s@]+$"#) || e.hasPrefix("-") { fallisciAccesso(T("Scrivi l'indirizzo email completo dell'account."), false); return }
        if altri(self).contains(where: { $0.servizio == servizio && $0.emailPulita.lowercased() == e.lowercased() && ($0.passo != .accesso || $0.attesaAccesso != nil) }) {
            fallisciAccesso(T("Questo account è già nell'elenco."), false)
            return
        }
        if google {
            email = e
            emailCollegata = e
            erroreAccesso = nil
            passo = .esportazione
            return
        }
        // un account ricordato prova prima con la sessione salvata
        if password.isEmpty && e != emailCollegata { fallisciAccesso(T("Scrivi la password dell'account Apple."), false); return }
        email = e
        codiceErrato = false
        registro = []
        await conta()
    }

    /// Accede e legge i conteggi in prova (--dry-run): non scarica nulla.
    private func conta() async {
        totale = -1
        video = -1
        conteggiChiusi = false
        elenco = .no
        fase = 0
        attesaAccesso = T("Collegamento ad Apple in corso. Può servire fino a un minuto.")
        erroreAccesso = nil
        await contaFonte()
    }

    private var fontiDaContare: [String] { scelte.tuttaLaLibreria ? ["", Scelte.album + "Videos"] : scelte.fonti }

    /// Un motore per fonte: appena dice il numero viene chiuso, perché l'elenco completo non serve.
    private func contaFonte() async {
        let vuota = temporanea.appendingPathComponent("conteggio")
        await avvia(download: false, argomentiComuni + argomentiFonte(fontiDaContare[fase]) + ["--directory", vuota.path, "--dry-run"])
        guard fase > 0, motore != nil else { return }
        let mio = giro
        Task { [weak self] in // i numeri già letti bastano per cominciare
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            guard let self, mio == giro, motore != nil, !conteggiChiusi else { return }
            conteggiChiusi = true
            await chiudiMotore()
            await continua()
        }
    }

    private func argomentiFonte(_ f: String) -> [String] {
        ["--username", email] + (f.hasPrefix(Scelte.libreria) ? ["--library=" + f.dropFirst(Scelte.libreria.count)] : f.hasPrefix(Scelte.album) ? ["--album=" + f.dropFirst(Scelte.album.count)] : [])
    }

    /// Filtri e opzioni validi per tutte le fonti.
    private var argomentiScelte: [String] {
        var a: [String] = []
        if scelte.tipo == .soloFoto { a.append("--skip-videos") }
        if scelte.tipo == .soloVideo { a.append("--skip-photos") }
        if let d = scelte.dal { a += ["--skip-created-before", d] }
        // il limite di icloudpd è un istante: per comprendere l'ultimo giorno serve la mezzanotte dopo
        if let d = scelte.al.flatMap(Giorno.data) { a += ["--skip-created-after", Giorno.iso(Metadati.calendario.date(byAdding: .day, value: 1, to: d)!)] }
        if scelte.completa { a.append("--set-exif-datetime") }
        return a
    }

    private var argomentiComuni: [String] {
        ["--password-provider", "console", "--mfa-provider", "console", "--log-level", "info", "--folder-structure", "{:%Y/%m}", // Anno/Mese, senza cartelle per giorno
         "--cookie-directory", sessioni.cartella(numero).path] + (adp ? ["--adp-web-access"] : [])
    }

    // MARK: librerie e album

    /// Chiede a iCloud le librerie condivise e gli album. Interrompe i conteggi, che scegli rifà.
    func leggiElenchi() async {
        if daImportare || letturaElenchi || album != nil { return }
        erroreElenchi = nil
        await elenca(.librerie)
    }

    private func elenca(_ quale: Elenco) async {
        elenco = quale
        elencati = []
        await avvia(download: false, argomentiComuni + ["--username", email, quale == .librerie ? "--list-libraries" : "--list-albums"])
    }

    private func elencoFinito(_ codice: Int32) async {
        if codice != 0 { elenco = .no; erroreElenchi = Self.spiega(ultimoErrore); return }
        if elenco == .librerie {
            librerie = elencati.filter { $0.hasPrefix("SharedSync-") }
            await elenca(.album)
            return
        }
        album = elencati.filter { $0 != "Recently Deleted" }
        elenco = .no
    }

    /// Applica le opzioni; con nil lascia quelle di prima. Se serve, rifà i conteggi.
    func scegli(_ nuove: Scelte?) async {
        let riconta = !daImportare && (!conteggiChiusi || (nuove != nil && nuove!.fonti != scelte.fonti))
        if let nuove { scelte = nuove }
        erroreRiepilogo = nil
        if riconta { await conta() }
    }

    private func fallisciAccesso(_ testo: String, _ dettagli: Bool) {
        passo = .accesso
        elenco = .no
        attesaAccesso = nil
        attesaCodice = nil
        erroreAccesso = testo
        dettagliAccesso = dettagli
    }

    /// Interrompe l'accesso e torna a email e password.
    func tornaAllAccesso() async {
        await chiudiMotore()
        if emailCollegata == nil { let (s, n) = (sessioni, numero); await Self.fuori { s.cancella(n) } }
        password = ""
        codice = ""
        codiceErrato = false
        riprendi = false
        elenco = .no
        erroreCodice = nil
        passo = .accesso
        attesaAccesso = nil
        attesaCodice = nil
        erroreAccesso = nil
    }

    // MARK: codice 2FA

    private func chiediCodice(_ domanda: String) {
        passo = .codice
        attesaCodice = nil
        attesaAccesso = nil
        codice = ""
        // "Please choose an option" appartiene alla vecchia verifica in due passaggi: prima si sceglie dove riceverlo
        soloScelta = domanda.hasPrefix("Please choose")
        istruzioniCodice = domanda.contains("over SMS") ? T("Scrivi il codice di 6 cifre arrivato via SMS al numero ") + smsScelto + "."
            : soloScelta ? T("Scegli qui sotto dove ricevere il codice.") : T("Un avviso è arrivato su iPhone, iPad o Mac: tocca Consenti e scrivi qui le 6 cifre.")
        telefoni = domanda.contains("device index") || soloScelta ? telefoniLetti : []
        telefoniLetti = []
        erroreCodice = codiceErrato ? T("Codice non corretto. Apple ne ha inviato uno nuovo: usa l'ultimo arrivato.") : nil
        codiceErrato = false
    }

    func inviaCodice() {
        if passo != .codice || attesaCodice != nil || soloScelta { return }
        erroreCodice = codice.count == 6 ? nil : T("Il codice è di 6 cifre.")
        if erroreCodice != nil { return }
        attesaCodice = T("Verifica del codice in corso…")
        motore?.rispondi(codice)
    }

    func inviaSms(_ t: NumeroSms) {
        smsScelto = t.numero
        erroreCodice = nil
        attesaCodice = T("Invio dell'SMS in corso…")
        motore?.rispondi(t.id)
    }

    // MARK: riepilogo

    private func vaiAlRiepilogo() {
        attesaAccesso = nil
        notaRiepilogo = nil
        guard passo != .riepilogo else { return }
        passo = .riepilogo
        emailCollegata = email
        password = "" // da qui basta la sessione
        attesaCodice = nil
        erroreRiepilogo = nil
        if destinazione.isEmpty { destinazione = cartellaProposta }
    }

    private var cartellaProposta: String {
        var immagini = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
        #if PROVA
        immagini = URL(fileURLWithPath: ambiente["FINTO_IMMAGINI"]!)
        #endif
        let radice = immagini.appendingPathComponent(google ? T("Foto Google") : daTelefono ? T("Foto dal telefono") : T("Foto iCloud"))
        if daTelefono { // due iPhone hanno lo stesso nome
            let n = Importatore.pulisci(email)
            return (1...99).lazy.map { radice.appendingPathComponent($0 == 1 ? n : "\(n) (\($0))").path }.first(where: cartellaLibera) ?? radice.path
        }
        func semplice(_ s: String) -> String { Importatore.pulisci(s.replacingOccurrences(of: "[^A-Za-z0-9._@-]", with: "_", options: .regularExpression)) }
        let breve = radice.appendingPathComponent(semplice(String(email.prefix { $0 != "@" }))).path
        return cartellaLibera(breve) ? breve : radice.appendingPathComponent(semplice(email)).path // mario@example.com e mario@example.org
    }

    /// Le foto di account diversi non devono mai finire nella stessa cartella.
    private func cartellaLibera(_ p: String) -> Bool {
        !altri(self).contains { Self.normale($0.passo == .download ? $0.cartella : $0.destinazione) == Self.normale(p) }
    }

    static func percorso(_ p: String) -> String { (p.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath }
    private static func normale(_ p: String) -> String { let p = percorso(p); return p.isEmpty ? "" : URL(fileURLWithPath: p).standardizedFileURL.resolvingSymlinksInPath().path.lowercased() }

    func cambiaCartella() {
        passo = .riepilogo
        erroreRiepilogo = nil
    }

    private nonisolated static func provaCartella(_ p: String) -> String? {
        guard p.hasPrefix("/") else { return T("Scegli una cartella con Sfoglia.") }
        let u = URL(fileURLWithPath: p), prova = u.appendingPathComponent(".prova-" + UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
            try Data().write(to: prova)
            try FileManager.default.removeItem(at: prova)
            return nil
        } catch { return T("Non riesco a scrivere in questa cartella. Scegline un'altra.") }
    }

    // MARK: esportazione di Google

    /// Cerca le esportazioni già scaricate. Con più account Google non si sa di chi sono: le sceglie l'utente.
    func cercaFile() async {
        func aspetta() -> (pagina: Bool, finito: Bool) {
            (passo == .esportazione && google && !fileScelti, google && scelte.automatico && passo == .download && esito == .finito)
        }
        let prima = aspetta()
        guard prima.pagina || prima.finito else { return }
        let trovati = altri(self).contains { $0.google } ? [] : await Self.fuori { Takeout.cerca() }
        let nuovi = trovati.filter { !gestiti.contains(Self.firma($0)) }
        let importa = scelte.automatico && !nuovi.isEmpty ? await Self.fuori { Takeout.ferme(nuovi) } : false
        if chiuso || aspetta() != prima { return }
        if importa {
            gestiti.formUnion(nuovi.map(Self.firma))
            cambiaFile()
            file = nuovi
            await usaFile()
            if pronto { await scarica() }
            return
        }
        if prima.finito || trovati == file { return }
        file = trovati
        erroreEsportazione = nil
    }

    private static func firma(_ f: String) -> String {
        let a = try? FileManager.default.attributesOfItem(atPath: f)
        return "\(f)|\(a?[.size] ?? 0)|\((a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
    }

    func scegliFile(_ scelti: [String]) {
        file = scelti.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        fileScelti = true
        erroreEsportazione = nil
    }

    /// Torna alla scelta dei file o del telefono, anche per importare di nuovo.
    func cambiaFile() {
        file = []
        fileScelti = false
        telefoniLiberi = []
        statoTelefono = nil
        erroreEsportazione = nil
        letto?.annulla()
        letto = nil
        passo = .esportazione
    }

    /// Legge i file e conta foto e video, senza estrarre nulla.
    func usaFile() async {
        if passo != .esportazione || file.isEmpty { return }
        await leggi(Takeout(file), T("In questi file non ci sono foto o video di Google Foto."))
    }

    /// Conta foto e video, senza copiare nulla.
    private func leggi(_ t: Importatore, _ vuoto: String) async {
        letto = t
        totale = -1
        video = -1
        conteggiChiusi = false
        vaiAlRiepilogo()
        if daTelefono { notaRiepilogo = T("Con molte foto può servire qualche minuto. Tieni il telefono sbloccato.") }
        let inizio = Date()
        var errore = await Self.esegui { try t.conta() }
        t.errori.forEach(annota)
        annota("elenco: \(t.conto.totale) in \(Int(Date().timeIntervalSince(inizio) * 1000)) ms")
        if chiuso || letto !== t { return }
        if errore == nil && t.conto.totale == 0 { errore = vuoto }
        if let errore {
            annota(errore)
            letto = nil
            passo = .esportazione
            erroreEsportazione = errore
            return
        }
        totale = t.conto.totale
        video = t.conto.video
        byteDaCopiare = t.byte
        conteggiChiusi = true
        notaRiepilogo = t.avvertenza
    }

    /// Il messaggio per l'utente se qualcosa non va.
    private static func esegui(_ f: @escaping @Sendable () throws -> Void) async -> String? {
        do { try await fuori(f); return nil }
        catch let e as Interrotta { return e.messaggio }
        catch is CancellationError { return nil }
        catch { return error.localizedDescription }
    }

    // MARK: telefono

    /// Apre la pagina che aspetta il telefono.
    func aspettaTelefono() {
        servizio = .telefono
        servizioScelto = true
        cambiaFile()
    }

    /// Telefoni collegati in questo momento. Se ce n'è uno solo, o è quello di questa riga, lo legge subito.
    func telefoniTrovati(_ tutti: [Dispositivo]) async {
        guard daTelefono, passo == .esportazione else { return }
        let miei = tutti.filter { d in !altri(self).contains { $0.daTelefono && $0.idTelefono == d.id } }
        let liberi = miei.filter(\.leggibile)
        let stato = tutti.isEmpty ? T("Nessun telefono, per ora.")
            : miei.isEmpty ? T("Già nell'elenco: ") + tutti.map(\.nome).joined(separator: ", ")
            : liberi.isEmpty ? T("Trovato: ") + miei[0].nome + T(". Sbloccalo e consenti l'accesso alle foto.")
            : T("Scegli quale importare:")
        if stato != statoTelefono || liberi != telefoniLiberi {
            statoTelefono = stato
            telefoniLiberi = liberi
            erroreEsportazione = nil // qualcosa è cambiato: vale la pena riprovare
        }
        if erroreEsportazione == nil, let d = idTelefono != nil ? liberi.first(where: { $0.id == idTelefono }) : liberi.count == 1 ? liberi[0] : nil { await usaTelefono(d) }
    }

    func usaTelefono(_ d: Dispositivo) async {
        if passo != .esportazione { return }
        if d.nome != email { destinazione = "" }
        telefono = d
        idTelefono = d.id
        email = d.nome
        erroreEsportazione = nil
        await leggi(Telefono(d), T("Su questo telefono non vedo foto o video. Sbloccalo, consenti l'accesso e riprova."))
        await continua()
    }

    private func importa(_ p: String) async {
        interrotto = false
        titolo = daTelefono ? T("Copio le foto…") : T("Ordino le foto…")
        // un telefono appena letto non va riletto
        let t: Importatore = !daTelefono ? Takeout(file) : letto ?? Telefono(telefono ?? Dispositivo(id: idTelefono ?? "", nome: email, leggibile: true, apple: false))
        let completa = scelte.completa
        letto = nil
        importatore = t
        importazioneFinita = false
        accendiTimer()
        let errore = await Self.esegui { try t.importa(URL(fileURLWithPath: p), completa: completa) }
        importazioneFinita = true
        t.errori.forEach(annota)
        leggiImportazione(t)
        if t !== importatore { return } // fermata: lo stato lo scrive chi l'ha fermata
        spegniTimer()
        if t.conto.discoPieno { importatore = nil; spazioEsaurito(); return }
        if let errore { importatore = nil; annota(errore); fermato(T("Importazione interrotta"), errore, true); return }
        let seguito = t.conto.falliti > 0 ? t.seMancano : await Self.fuori { t.conclusione() }
        if t !== importatore { return }
        importatore = nil
        fine()
        nota = falliti > 0 ? (nota ?? "") + seguito : seguito
    }

    private func leggiImportazione(_ t: Importatore) {
        let c = t.conto
        if c.totale > 0 { daContare = c.totale }
        contati = c.fatti
        salvati = c.salvati
        falliti = c.falliti
        fileCorrente = c.file
    }

    /// Avviso se lo spazio sembra poco; nil se basta o non si sa. Per iCloud, che non dice quanto pesano i file, è una stima.
    private nonisolated static func provaSpazio(_ p: String, serve byte: Int64) -> String? {
        let u = URL(fileURLWithPath: p)
        guard var libero = spazioLibero(u) else { return nil } // dischi di rete: se ne accorge il download
        #if PROVA
        libero = Int64(ambiente["FINTO_SPAZIO"] ?? "") ?? libero
        #endif
        var serve = byte
        if serve <= libero { return nil }
        if let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: [.fileSizeKey]) { // già scaricati
            for case let f as URL in e { serve -= Int64((try? f.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        }
        if serve <= libero { return nil }
        return T("Lo spazio potrebbe non bastare: servono circa ") + giga(serve) + T(" e sono liberi ") + giga(libero) + T(". Scegli un altro disco, oppure premi di nuovo per continuare lo stesso.")
    }

    nonisolated static func spazioLibero(_ u: URL) -> Int64? {
        let v = try? u.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        if let n = v?.volumeAvailableCapacityForImportantUsage, n > 0 { return n } // zero sui dischi che non lo sanno dire
        return v?.volumeAvailableCapacity.map(Int64.init)
    }

    nonisolated static func giga(_ b: Int64) -> String { (Double(b) / 1e9).formatted(.number.precision(.fractionLength(1)).locale(Testi.locale)) + " GB" }

    // MARK: download

    func scarica() async {
        if inAvvio { return }
        inAvvio = true
        let p = Self.percorso(destinazione)
        var errore = !p.isEmpty && !cartellaLibera(p) ? T("Un altro account usa già questa cartella. Scegline una diversa.") : nil
        if errore == nil { errore = await Self.fuori { Self.provaCartella(p) } }
        if errore == nil && spazioAccettato != p {
            let v = Int64(max(0, video)), foto = Int64(totale) - v
            let serve = daImportare ? byteDaCopiare : 3_000_000 * (scelte.tipo == .soloVideo ? 0 : foto) + 50_000_000 * (scelte.tipo == .soloFoto ? 0 : v)
            errore = await Self.fuori { Self.provaSpazio(p, serve: serve) }
            if errore != nil { spazioAccettato = p } // l'utente lo sa: la prossima volta si parte
        }
        inAvvio = false
        if chiuso { return }
        if let errore {
            passo = .riepilogo
            erroreRiepilogo = errore
            return
        }
        cartella = p
        daContare = totale
        contati = 0
        salvati = 0
        falliti = 0
        nonElencati = 0
        completato = false
        dettagliDownload = false
        conteggiChiusi = true
        elenco = .no
        riprendi = false
        erroreRiepilogo = nil
        fileCorrente = ""
        passo = .download
        esito = .attivo
        titolo = T("Preparo il download…")
        nota = nil
        if daImportare { await importa(p) } else { await passaggio() }
    }

    /// Un giro completo del motore su tutte le fonti scelte.
    private func passaggio() async {
        fase = 0
        prima = 0
        totaleFase = 0
        await avvia(download: true, argomentiComuni + scelte.fonti.flatMap { argomentiFonte($0) + ["--directory", cartella] + argomentiScelte })
    }

    func ferma() async {
        if esito != .attivo { return }
        interrotto = true
        esito = .inFermata
        titolo = T("Mi fermo…")
        nota = nil
        await chiudiMotore()
        fermato(T("Download fermato"), completato ? nil : T("Premi Riprendi per continuare: i file già scaricati vengono saltati."), false)
        interrottoDaUtente = true
    }

    private func fermato(_ t: String, _ n: String?, _ dettagli: Bool) {
        passo = .download
        esito = .fermo
        interrottoDaUtente = false
        titolo = t
        nota = n
        dettagliDownload = dettagli
    }

    private func spazioEsaurito() { fermato(T("Spazio esaurito"), T("Il disco è pieno. Libera spazio e premi Riprendi, oppure scegli una cartella su un altro disco."), true) }

    /// Un passaggio completo è terminato senza errori del motore.
    private func passaggioFinito() {
        completato = true
        contati = daContare - nonElencati // l'ultima lettura può essere rimasta indietro
        fileCorrente = ""
    }

    private func fine() {
        passaggioFinito()
        dettagliDownload = falliti > 0
        if falliti > 0 {
            esito = .incompleto
            titolo = T("Mancano alcuni file")
            nota = (falliti == 1 ? T("1 file non è stato scaricato.") : N(falliti) + T(" file non sono stati scaricati.")) + T(" Premi Riprendi per riprovare solo quelli.")
                + (daImportare ? "" : T(" Se restano fuori, possono essere danneggiati su iCloud."))
        } else {
            esito = .finito
            titolo = T("Tutto scaricato")
            nota = nonElencati > 0 ? T("iCloud ne conta ") + N(nonElencati) + T(" in più di quelli che mette a disposizione.") : nil
        }
    }

    /// Tra un controllo periodico e l'altro il motore è chiuso: lo riapre il timer.
    private func aspettaProssimo(_ codice: Int32) {
        if codice == 0 { passaggioFinito() }
        esito = .attivo
        dettagliDownload = codice != 0 || falliti > 0
        var minuto = 60.0
        #if PROVA
        minuto = Double(ambiente["FINTO_MINUTO"] ?? "") ?? minuto
        #endif
        prossimo = Date().addingTimeInterval(Double(minuti) * minuto)
        accendiTimer()
        mostraAttesa()
    }

    private func mostraAttesa() {
        guard let prossimo else { return }
        let bene = completato && falliti == 0
        let t = bene ? T("Tutto scaricato") : T("In attesa di riprovare")
        let n = T("Prossimo controllo tra ") + "\(max(1, Int((prossimo.timeIntervalSinceNow / 60).rounded(.up))))" + T(" min. Lascia aperto il programma.")
            + (bene ? "" : "\n" + (falliti > 0 ? N(falliti) + T(" file non riusciti.") : Self.spiega(ultimoErrore)))
        if titolo != t { titolo = t }
        if nota != n { nota = n }
    }

    private func accendiTimer() {
        spegniTimer()
        timer = .scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.controlla() } }
    }

    private func spegniTimer() { timer?.invalidate(); timer = nil }

    private func controlla() {
        if let importatore { leggiImportazione(importatore); return }
        guard let p = prossimo else { return }
        if Date() < p { mostraAttesa(); return }
        prossimo = nil
        spegniTimer()
        Task { await passaggio() }
    }

    // MARK: dialogo con il motore

    private var temporanea: URL { FileManager.default.temporaryDirectory.appendingPathComponent("Media Online Extractor-\(ProcessInfo.processInfo.processIdentifier)/account\(numero)") }

    private func avvia(download: Bool, _ argomenti: [String]) async {
        let mio = await chiudiMotore()
        guard mio == giro, !chiuso else { return }
        perDownload = download
        interrotto = false
        inviiPassword = 0
        ultimoErrore = ""
        telefoniLetti = []
        let (s, n, t) = (sessioni, numero, temporanea)
        do {
            try await Self.fuori {
                try s.prepara(n)
                try FileManager.default.createDirectory(at: t.appendingPathComponent("conteggio"), withIntermediateDirectories: true)
            }
            guard mio == giro, !chiuso else { return }
            let m = Motore(argomenti: argomenti, sessione: s.cartella(n), temporanea: t)
            m.riga = { [weak self, weak m] r in if let self, m === motore { riga(r) } }
            m.domanda = { [weak self, weak m] d in if let self, m === motore { chiediCodice(d) } }
            m.chiedePassword = { [weak self, weak m] in if let self, m === motore { mandaPassword() } }
            m.avanzamento = { [weak self, weak m] fatti, _ in if let self, m === motore, perDownload, !completato { contati = max(contati, prima + fatti) } }
            m.fine = { [weak self, weak m] codice in if let self, m === motore { Task { await self.uscito(codice) } } }
            motore = m
            try m.avvia()
        } catch {
            motore = nil
            annota("\(error)")
            lasciaSessione()
            await spegnimento?.value
            let problema = T("Non riesco ad avviare il motore di download.")
            if download { fermato(T("Download non avviato"), problema, true) } else { fallisciAccesso(problema, true) }
        }
    }

    private func mandaPassword() {
        if !password.isEmpty && inviiPassword < 3 {
            inviiPassword += 1
            motore?.rispondi(password)
            return
        }
        Task {
            await chiudiMotore()
            if !perDownload && totale >= 0 && passo == .riepilogo { conteggiChiusi = true; await continua(); return } // il totale c'è già
            // account ricordato: la sessione salvata non basta più
            fallisciAccesso(T("La sessione Apple è scaduta. Scrivi di nuovo la password."), false)
        }
    }

    private func uscito(_ codice: Int32) async {
        motore = nil
        let mio = giro
        lasciaSessione()
        await spegnimento?.value
        if mio == giro, !chiuso { await terminato(codice) }
    }

    /// Chiude il motore, poi cifra o cancella la sessione. Chi vuole avviarne un altro aspetta che abbia finito.
    private func lasciaSessione(fermando m: Motore? = nil) {
        let (s, n, t, via, prima) = (sessioni, numero, temporanea, dimenticato, spegnimento)
        spegnimento = Task {
            await prima?.value
            await Self.fuori {
                m?.ferma()
                if via { s.cancella(n) } else { s.cifra(n) }
                try? FileManager.default.removeItem(at: t)
            }
        }
    }

    private func terminato(_ codice: Int32) async {
        if codice != 0 && !adp && (ultimoErrore.contains("ACCESS_DENIED") || ultimoErrore.contains("Advanced Data Protection")) {
            // Protezione avanzata dei dati: si riprova chiedendo il consenso su un dispositivo Apple
            adp = true
            await ripeti()
            return
        }
        if codice != 0 && ultimoErrore.corrisponde(#"Failed to (verify|send) two-(factor|step)"#) {
            // un codice sbagliato chiude il motore: si riparte e Apple ne invia uno nuovo
            codiceErrato = ultimoErrore.contains("verify")
            attesaCodice = T("Codice non accettato. Ne chiedo uno nuovo…")
            await ripeti()
            return
        }
        if elenco != .no { await elencoFinito(codice); return }
        if !perDownload {
            conteggiChiusi = true
            if totale >= 0 { vaiAlRiepilogo(); await continua() } else { fallisciAccesso(Self.spiega(ultimoErrore), true) }
            return
        }
        if minuti > 0 && (codice == 0 || !Self.serveUtente(ultimoErrore)) { aspettaProssimo(codice) }
        else if codice == 0 { fine() }
        else { fermato(T("Download interrotto"), Self.spiega(ultimoErrore), true) }
    }

    private func ripeti() async {
        if perDownload { await passaggio() } else if elenco != .no { await elenca(elenco) } else { await contaFonte() }
    }

    private func annota(_ r: String) {
        registro.append(r)
        if registro.count > 1500 { registro.removeFirst(500) }
        Registro.scrivi(numero, r)
    }

    private func riga(_ r: String) {
        annota(r)
        if let m = Self.rxTelefono.gruppi(r) { telefoniLetti.append(NumeroSms(id: m[1], numero: m[2].trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "SMS to ", with: ""))); return }
        if r.contains("you're all set up") {
            attesaCodice = nil
            if perDownload { passo = .download } else { vaiAlRiepilogo() }
            return
        }
        if r.contains("Plug in a security key") {
            attesaAccesso = T("Questo account usa una chiave di sicurezza: inseriscila nel computer e toccala.")
            return
        }
        if r.contains("Approve the iCloud web access request") {
            let avviso = T("Questo account usa la Protezione avanzata dei dati: approva la richiesta arrivata su iPhone, iPad o Mac.")
            if perDownload { nota = avviso } else if passo == .riepilogo { notaRiepilogo = avviso } else { attesaAccesso = avviso }
            return
        }
        if elenco != .no, !r.trimmingCharacters(in: .whitespaces).isEmpty, r != "Albums:", !Self.rxData.trova(r) { elencati.append(r) }
        if r.contains(" ERROR ") || r.contains("Error:") { ultimoErrore = r }

        if let m = Self.rxTotale.gruppi(r) {
            let n = m[1].lowercased() == "the first" ? 1 : Int(m[1]) ?? 0
            if !perDownload { Task { await conteggio(n) }; return }
            if fase == 0 {
                prima = 0
                falliti = 0
                nonElencati = 0
                completato = false
                dettagliDownload = false
            } else { prima += totaleFase }
            fase += 1
            totaleFase = n
            contati = prima
            daContare = fase < scelte.fonti.count ? max(prima + n, totale) : prima + n
            titolo = T("Scarico le foto…")
            nota = nil
            return
        }
        if !perDownload { return }
        if let m = Self.rxSalvato.gruppi(r) {
            salvati += 1
            fileCorrente = (m[1].trimmingCharacters(in: .whitespaces) as NSString).lastPathComponent
        } else if Self.rxDiscoPieno.trova(r) {
            if interrotto { return }
            interrotto = true
            Task { await chiudiMotore(); spazioEsaurito() }
        } else if Self.rxFallito.trova(r) { falliti += 1 }
        else if let m = Self.rxDifferenza.gruppi(r) { nonElencati += (Int(m[1]) ?? 0) - (Int(m[2]) ?? 0) }
    }

    private func conteggio(_ n: Int) async {
        guard motore != nil, elenco == .no else { return }
        if !scelte.tuttaLaLibreria { totale = max(0, totale) + n } else if totale < 0 { totale = n } else { video = n }
        fase += 1
        if fase >= fontiDaContare.count { conteggiChiusi = true }
        vaiAlRiepilogo()
        let mio = await chiudiMotore() // il numero basta
        guard mio == giro, passo == .riepilogo, !inAvvio, elenco == .no else { return }
        if conteggiChiusi { await continua() } else { await contaFonte() }
    }

    /// Chiude il motore o l'importazione. Restituisce il giro: se poi è cambiato, qualcun altro ha preso il comando.
    @discardableResult private func chiudiMotore() async -> Int {
        giro += 1
        let mio = giro
        prossimo = nil
        spegniTimer()
        if let t = importatore {
            importatore = nil
            t.annulla()
            for _ in 0..<100 where !importazioneFinita { try? await Task.sleep(nanoseconds: 100_000_000) } // un telefono bloccato può non rispondere
        }
        if let m = motore {
            motore = nil
            lasciaSessione(fermando: m)
        }
        await spegnimento?.value
        return mio
    }

    /// Chiude tutto; con "dimentica" cancella anche la sessione Apple di questo account.
    func chiudi(dimentica: Bool) async {
        chiuso = true
        dimenticato = dimentica
        letto?.annulla()
        await chiudiMotore()
        password = ""
        lasciaSessione()
        await spegnimento?.value
    }

    var dettagliTecnici: String { registro.joined(separator: "\n") }

    /// Errori che un'altra prova tra un'ora non risolve.
    private static func serveUtente(_ e: String) -> Bool {
        e.corrisponde(#"-20101|Invalid email/password|-20209|locked|ACCESS_DENIED|Advanced Data Protection|Web access to iCloud data is disabled|web access approval|KeyError|Unknown library"#)
    }

    private static func spiega(_ e: String) -> String {
        let piccolo = e.lowercased()
        if e.contains("-20101") { return T("Email o password non corretti.") }
        if e.contains("-20209") || piccolo.contains("locked") { return T("Apple ha bloccato l'account per sicurezza. Va sbloccato su iforgot.apple.com.") }
        if e.contains("Invalid email/password") { return T("Email o password non corretti.") } // dopo: Apple scrive così anche per un account bloccato
        if e.contains("ACCESS_DENIED") || e.contains("Advanced Data Protection") {
            return T("Apple nega l'accesso alle foto. Su iPhone: Impostazioni > nome > iCloud. Attiva \"Accedi ai dati di iCloud sul web\", poi riprova e approva la richiesta che arriva sul telefono.")
        }
        if e.contains("Web access to iCloud data is disabled") { return T("Su iPhone attiva Impostazioni > nome > iCloud > \"Accedi ai dati di iCloud sul web\", poi riprova.") }
        if e.contains("web access approval") { return T("La richiesta non è stata approvata in tempo. Riprova e approvala su iPhone, iPad o Mac.") }
        if e.contains("KeyError") || e.contains("Unknown library") { return T("Un album o una libreria scelti non esistono più. Apri Opzioni e scegli di nuovo.") }
        if e.contains("indexing") { return T("iCloud sta ancora preparando la libreria foto. Riprova più tardi.") }
        if e.contains("iCloud listed only") { return T("iCloud ha interrotto l'elenco prima della fine. Premi Riprendi per scaricare il resto.") }
        if e.contains("503") || e.contains("Service Temporarily") { return T("Apple al momento non risponde. Riprova tra qualche minuto.") }
        if ["connect", "max retries", "resolve", "timed out", "timeout"].contains(where: piccolo.contains) { return T("Connessione a iCloud non riuscita. Controlla Internet e riprova.") }
        let resto = e.replacingOccurrences(of: #"^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d ERROR\s+"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return resto.isEmpty ? T("Il motore di download si è chiuso senza spiegazioni. Riprova.") : T("Apple o il motore di download hanno risposto: ") + resto
    }
}

/// Giorni come testo: aaaa-mm-gg nel programma, come li scrive l'utente nella finestra.
enum Giorno {
    private static func formato(_ f: String) -> DateFormatter {
        let d = DateFormatter()
        d.calendar = Metadati.calendario
        d.locale = Locale(identifier: "en_US_POSIX")
        d.dateFormat = f
        return d
    }
    static func data(_ iso: String) -> Date? { formato("yyyy-MM-dd").date(from: iso) }
    static func iso(_ d: Date) -> String { formato("yyyy-MM-dd").string(from: d) }
    static func breve(_ iso: String) -> String { data(iso).map { $0.formatted(.dateTime.day().month(.twoDigits).year().locale(Testi.locale)) } ?? iso }
}
