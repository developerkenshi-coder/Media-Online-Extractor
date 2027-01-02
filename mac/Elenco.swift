import Combine
import Foundation

/// L'elenco degli account e tutto ciò che li riguarda insieme: ricordarli, cercare file e telefoni, avvisare. Non conosce la finestra.
@MainActor final class Elenco: ObservableObject {
    private static let massimo = 20

    private let sessioni = Sessioni()
    private var ascolti: [Int: AnyCancellable] = [:]
    private var salvati: [Ricordo]?
    private var avvisati: [Int: String] = [:] // l'ultima notizia già vista o segnalata
    private var timer: [Timer] = []
    private var attivita: NSObjectProtocol?
    private var inAggiornamento = false, cercoTelefoni = false
    private(set) var chiuso = false

    @Published private(set) var account: [Account] = []
    @Published var scelto: Account! { didSet { aggiorna() } }
    @Published private(set) var erroreSalvataggio = false
    @Published private(set) var nuovaVersione: String?
    /// Stato complessivo, con almeno due download.
    @Published private(set) var insieme: String?
    /// Percentuale di quello che si sta scaricando; nil se non si scarica nulla.
    @Published private(set) var percento: Int?

    /// Una notizia che l'utente, con la finestra chiusa, non ha visto.
    var avvisa: (Account, String) -> Void = { _, _ in }

    init() {
        Motore.chiudiOrfani()
        let ricordi = Dati.ricordi(massimo: Self.massimo)
        sessioni.tieni(ricordi.map(\.numero))
        for r in ricordi { nuovo(r.numero).carica(r) }
        for a in account { Task { await a.inizia() } }
        if account.isEmpty { aggiungi() } else { scelto = account[0] }
        var passo = 3.0
        #if PROVA
        passo = 0.3
        #endif
        timer = [
            .scheduledTimer(withTimeInterval: passo, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.cerca() } },
            .scheduledTimer(withTimeInterval: 86_400, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.cercaAggiornamenti() } }
        ]
        cercaAggiornamenti()
    }

    private func cerca() {
        for a in account { Task { await a.cercaFile() } }
        cercaTelefoni()
    }

    private func cercaTelefoni() {
        let telefoni = account.filter(\.daTelefono)
        guard !cercoTelefoni, !telefoni.isEmpty else { return }
        guard telefoni.contains(where: { $0.passo == .esportazione }) else {
            Telefoni.qui.riposa(tranne: Set(telefoni.compactMap(\.idTelefono)))
            return
        }
        cercoTelefoni = true
        let trovati = Telefoni.qui.cerca()
        cercoTelefoni = false
        for a in account { Task { await a.telefoniTrovati(trovati) } }
    }

    private func cercaAggiornamenti() { Task { if let v = await Aggiornamenti.cerca() { nuovaVersione = v } } }

    // MARK: elenco

    var pieno: Bool { account.count >= Self.massimo }
    var pronti: Int { account.filter(\.pronto).count }
    var inCorso: Int { account.filter { $0.scaricando && !$0.completato }.count }
    var piuGoogle: Bool { account.filter(\.google).count > 1 }

    private func nuovo(_ n: Int) -> Account {
        let a = Account(n, sessioni) { [weak self] uno in self?.account.filter { $0 !== uno } ?? [] }
        account.append(a)
        ascolti[n] = a.objectWillChange.sink { [weak self] in self?.aggiorna() }
        return a
    }

    func aggiungi() { _ = vuoto() }

    /// Seleziona il modulo vuoto, uno solo alla volta. Nil se l'elenco è pieno.
    private func vuoto() -> Account? {
        var a = account.first { $0.passo == .accesso && $0.attesaAccesso == nil && $0.email.trimmingCharacters(in: .whitespaces).isEmpty }
        if a == nil, let n = (1...Self.massimo).first(where: { i in !account.contains { $0.numero == i } }) { a = nuovo(n) }
        if let a { scelto = a }
        return a
    }

    func aggiungiTelefono() {
        if let a = account.first(where: { $0.daTelefono && $0.passo == .esportazione }) { scelto = a; return }
        vuoto()?.aspettaTelefono()
    }

    func importa(_ d: Dispositivo, da a: Account) async {
        var riga = a
        // la riga di un telefono ricordato resta sua
        if let suo = a.idTelefono, suo != d.id, a.email != d.nome {
            guard let v = vuoto() else { return }
            riga = v
            riga.aspettaTelefono()
        }
        await riga.usaTelefono(d)
    }

    func togli(_ a: Account) async {
        await a.chiudi(dimentica: true)
        guard !chiuso, let i = account.firstIndex(where: { $0 === a }) else { return }
        account.remove(at: i)
        ascolti[a.numero] = nil
        avvisati[a.numero] = nil
        if account.isEmpty { aggiungi() } else if scelto === a { scelto = account[min(i, account.count - 1)] }
        aggiorna()
    }

    /// Partono tutti insieme: ogni account ha il suo motore.
    func scaricaTutti() { for a in account where a.pronto { Task { await a.scarica() } } }

    /// Per gli indirizzi aziendali il servizio si capisce da chi gestisce la posta del dominio.
    func riconosciDominio(_ a: Account) async {
        let indirizzo = a.email
        guard !a.servizioScelto, !a.google, let dominio = Rx(#"@([a-z0-9-]+(?:\.[a-z0-9-]+)+)$"#).gruppi(indirizzo.trimmingCharacters(in: .whitespaces))?[1] else { return }
        let s = await Task.detached { Dominio.riconosci(dominio) }.value
        // nel frattempo può essere cambiato tutto
        if let s, !chiuso, a.email == indirizzo, !a.servizioScelto, a.passo == .accesso, a.attesaAccesso == nil { a.servizio = s }
    }

    // MARK: stato complessivo

    /// I cambiamenti arrivano a raffica, e prima di essere applicati: si guarda una volta sola, subito dopo.
    private func aggiorna() {
        if inAggiornamento { return }
        inAggiornamento = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [self] in inAggiornamento = false; generale() }
    }

    private func generale() {
        if chiuso { return }
        let dl = account.filter { $0.passo == .download }
        let fatti = dl.reduce(0) { $0 + $1.contati }, tutti = dl.reduce(0) { $0 + $1.daContare }
        let finiti = !dl.isEmpty && dl.allSatisfy { $0.percento == 100 }
        let pc = finiti ? 100 : tutti == 0 ? 0 : min(99, 100 * fatti / tutti)
        let riga = dl.count < 2 ? nil : T("In tutto ") + "\(pc)%, " + N(fatti) + T(" di ") + N(tutti)
        if riga != insieme { insieme = riga }
        let p = inCorso > 0 ? pc : nil
        if p != percento { percento = p }
        objectWillChange.send() // i pulsanti "Scarica tutti" e "solo questo" dipendono da tutti gli account

        // il Mac non si addormenta durante un download; tra un controllo periodico e l'altro può farlo
        let lavoro = account.contains { $0.scaricando && $0.prossimo == nil }
        if lavoro, attivita == nil { attivita = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Download") }
        else if !lavoro, let a = attivita { ProcessInfo.processInfo.endActivity(a); attivita = nil }
        salva()

        for a in account {
            // durante un controllo periodico la notizia manca solo per un momento: non va ripetuta
            guard let notizia = a.notizia else { if !a.scaricando { avvisati[a.numero] = nil }; continue }
            if avvisati[a.numero] == notizia { continue }
            avvisati[a.numero] = notizia
            avvisa(a, notizia)
        }
    }

    private func salva() {
        let ricordi = account.compactMap(\.daRicordare)
        if ricordi == salvati && !erroreSalvataggio { return }
        let riuscito = Dati.scrivi(ricordi, "account.json")
        if riuscito { salvati = ricordi }
        if erroreSalvataggio == riuscito { erroreSalvataggio = !riuscito }
    }

    /// Chiude i motori e cancella le sessioni Apple degli account non ricordati.
    func chiudi() async {
        if chiuso { return }
        salva()
        chiuso = true
        timer.forEach { $0.invalidate() }
        if let attivita { ProcessInfo.processInfo.endActivity(attivita) }
        await withTaskGroup(of: Void.self) { g in
            for a in account { let via = a.daRicordare == nil; g.addTask { await a.chiudi(dimentica: via) } }
        }
        Registro.attendi()
    }
}
