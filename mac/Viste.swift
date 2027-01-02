import SwiftUI
import UniformTypeIdentifiers

/// Quello che la finestra mostra sopra alle pagine.
@MainActor final class Pannelli: ObservableObject {
    enum Quale { case opzioni, impostazioni, chiusura }
    @Published var aperto: Quale?
    @Published var impostazioni: Impostazioni = Dati.leggi("impostazioni.json") ?? Impostazioni() { didSet { _ = Dati.scrivi(impostazioni, "impostazioni.json") } }
    /// Chiude il programma senza altre domande.
    var esci: () -> Void = {}
    var nascondi: () -> Void = {}
}

func apri(_ indirizzo: String) { NSWorkspace.shared.open(URL(string: indirizzo)!) }
private let kofi = "https://ko-fi.com/kenshi1299"

struct Principale: View {
    @ObservedObject var elenco: Elenco
    @ObservedObject var pannelli: Pannelli

    var body: some View {
        ZStack {
            GeometryReader { g in
                let resto = g.size.width - 220
                HStack(spacing: 0) {
                    Lato(elenco: elenco, pannelli: pannelli).frame(width: 220)
                    Scena(a: elenco.scelto).frame(width: resto * 35 / 86)
                    Pagina(elenco: elenco, pannelli: pannelli, a: elenco.scelto).id(elenco.scelto.numero).frame(width: resto * 51 / 86)
                }
            }
            .disabled(pannelli.aperto != nil)
            .accessibilityHidden(pannelli.aperto != nil)
            if let p = pannelli.aperto {
                Color(esa: 0x1F2933).opacity(0.65).accessibilityHidden(true)
                switch p {
                case .opzioni: PannelloOpzioni(pannelli: pannelli, a: elenco.scelto).riquadro(520)
                case .impostazioni: PannelloImpostazioni(pannelli: pannelli).riquadro(430)
                case .chiusura: PannelloChiusura(elenco: elenco, pannelli: pannelli).riquadro(430)
                }
            }
        }
        .font(.system(size: 14))
        .foregroundColor(Tinta.testo)
        .background(Tinta.carta)
        .tint(Tinta.accento)
        .frame(minWidth: 900, minHeight: 480)
        .onChange(of: elenco.scelto.passo) { p in if pannelli.aperto == .opzioni, p != .riepilogo { pannelli.aperto = nil } } // sessione scaduta nel frattempo
    }
}

private extension View {
    func riquadro(_ largo: CGFloat) -> some View { modifier(Riquadro(largo: largo)) }
}

/// Riquadro al centro della finestra, alto quanto il contenuto; se non c'entra, scorre.
private struct Riquadro: ViewModifier {
    let largo: CGFloat
    @State private var alto: CGFloat = 0
    func body(content: Content) -> some View {
        GeometryReader { g in
            ScrollView {
                content.padding(.horizontal, 30).padding(.vertical, 24).background(GeometryReader { Color.clear.preference(key: Altezza.self, value: $0.size.height) })
            }
            .onPreferenceChange(Altezza.self) { alto = $0 }
            .frame(width: largo, height: min(alto, g.size.height - 24))
            .background(RoundedRectangle(cornerRadius: 10).fill(Tinta.carta))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .position(x: g.size.width / 2, y: g.size.height / 2)
        }
    }
}

private struct Altezza: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

// MARK: elenco degli account

private struct Lato: View {
    @ObservedObject var elenco: Elenco
    @ObservedObject var pannelli: Pannelli

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(verbatim: "Account").font(.system(size: 16, weight: .semibold))
                Spacer()
                Button(T("Impostazioni")) { pannelli.aperto = .impostazioni }.buttonStyle(.collegamento).font(.system(size: 13))
            }
            .padding(.leading, 11).padding(.trailing, 6).padding(.bottom, 6)
            ScrollView {
                VStack(spacing: 4) { ForEach(elenco.account) { a in Riga(a: a, scelto: a === elenco.scelto) { elenco.scelto = a } } }.padding(1)
            }
            Group {
                if let t = elenco.insieme { Text(t).font(.system(size: 13, weight: .semibold)).padding(.top, 8) }
                if elenco.erroreSalvataggio { Text(T("Non riesco a salvare gli account su questo computer.")).font(.system(size: 12)).foregroundColor(Tinta.errore).padding(.top, 8) }
                Ricordami(a: elenco.scelto).id(elenco.scelto.numero).padding(.top, 8).padding(.bottom, 12)
                if let v = elenco.nuovaVersione { Button(T("Nuova versione ") + v + T(": scaricala")) { NSWorkspace.shared.open(Aggiornamenti.pagina) }.buttonStyle(.collegamento).font(.system(size: 13)).padding(.bottom, 8) }
            }
            .padding(.leading, 11)
            Group {
                Button(T("Importa dal telefono")) { elenco.aggiungiTelefono() }.buttonStyle(.secondario).padding(.bottom, 8)
                Button(T("Aggiungi account")) { elenco.aggiungi() }.buttonStyle(.secondario)
            }
            .disabled(elenco.pieno)
        }
        .padding(.horizontal, 12).padding(.top, 30).padding(.bottom, 28)
    }
}

private struct Ricordami: View {
    @ObservedObject var a: Account
    var body: some View {
        Toggle(a.daTelefono ? T("Ricorda questo telefono") : T("Ricorda questo account"), isOn: $a.ricorda).toggleStyle(.checkbox).font(.system(size: 13))
            .help(T("Alla prossima apertura ritrovi l'account già collegato. La password non viene salvata."))
    }
}

private struct Riga: View {
    @ObservedObject var a: Account
    let scelto: Bool, scegli: () -> Void
    @State private var sopra = false

    var body: some View {
        Button(action: scegli) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(a.nome).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: 0)
                    if a.serveAttenzione { Circle().fill(Tinta.attenzione).frame(width: 9, height: 9).help(T("Serve il tuo intervento")) }
                }
                Text(a.rigaElenco).font(.system(size: 12)).foregroundColor(Tinta.tenue).lineLimit(1)
                Barra(percento: a.percento, alta: 4).padding(.top, 3).opacity(a.passo == .download ? 1 : 0)
            }
            .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 9)
            .background(RoundedRectangle(cornerRadius: 7).fill(scelto ? Tinta.scelto : sopra ? Tinta.sopra : .clear))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(scelto ? Tinta.sceltoRiga : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { sopra = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(a.nome)
        .accessibilityValue(a.riassunto)
        .accessibilityAddTraits(scelto ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { scegli() }
    }
}

// MARK: pagine

private struct Pagina: View {
    let elenco: Elenco, pannelli: Pannelli
    @ObservedObject var a: Account

    var body: some View {
        GeometryReader { g in
            ScrollView {
                Group {
                    switch a.passo {
                    case .accesso: PaginaAccesso(elenco: elenco, a: a)
                    case .codice: PaginaCodice(a: a)
                    case .esportazione: if a.daTelefono { PaginaTelefono(elenco: elenco, a: a) } else { PaginaEsportazione(elenco: elenco, a: a) }
                    case .riepilogo: PaginaRiepilogo(elenco: elenco, pannelli: pannelli, a: a)
                    case .download: PaginaDownload(elenco: elenco, a: a)
                    }
                }
                .frame(maxWidth: 620, alignment: .topLeading)
                .padding(.horizontal, 42).padding(.top, 30).padding(.bottom, 28)
                .frame(maxWidth: .infinity, minHeight: g.size.height)
            }
        }
    }
}

private struct Passo_: View {
    let n: Int, titolo: String
    init(_ n: Int, _ t: String) { self.n = n; titolo = t }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(T("Passo ") + "\(n)" + T(" di 4")).corpo()
            Text(titolo).titolo()
        }
    }
}

private struct PaginaAccesso: View {
    @ObservedObject var elenco: Elenco
    @ObservedObject var a: Account
    @FocusState private var fuoco: Campo?
    private enum Campo { case email, password }

    var body: some View {
        let attesa = a.attesaAccesso != nil
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Passo_(1, T("Collega un account"))
                Spacer()
                Kofi()
            }
            .padding(.bottom, 22)
            Group {
                Text(verbatim: "Email").etichetta().padding(.bottom, 6)
                TextField("", text: Binding(get: { a.email }, set: { if $0 != a.email { a.scriviEmail($0) } })).font(.system(size: 15)).focused($fuoco, equals: .email).campo(attivo: fuoco == .email)
                    .textContentType(.username).disableAutocorrection(true).accessibilityLabel("Email")
                    .onSubmit { if a.google { accedi() } else { fuoco = .password } }
                Picker("", selection: Binding(get: { a.servizio }, set: { a.servizio = $0; a.servizioScelto = true; a.erroreAccesso = nil })) {
                    Text(verbatim: "iCloud").tag(Servizio.icloud)
                    Text(verbatim: "Google Foto").tag(Servizio.google)
                }
                .pickerStyle(.radioGroup).horizontalRadioGroupLayout().labelsHidden().padding(.top, 12)
                if !a.google {
                    Text(T("Password dell'account Apple")).etichetta().padding(.top, 16).padding(.bottom, 6)
                    SecureField("", text: $a.password).font(.system(size: 15)).focused($fuoco, equals: .password).campo(attivo: fuoco == .password).accessibilityLabel("Password").onSubmit(accedi)
                }
                Button(a.google ? T("Continua") : T("Accedi"), action: accedi).buttonStyle(.primario).padding(.top, 22)
            }
            .disabled(attesa)
            if attesa || elenco.account.count > 1 {
                Button(T("Annulla")) { Task { if a.attesaAccesso != nil { await a.tornaAllAccesso() } else { await elenco.togli(a) } } }.buttonStyle(.collegamento).padding(.top, 8)
            }
            if let t = a.attesaAccesso { Attesa(t) }
            if !attesa, let e = a.erroreAccesso {
                Text(e).errore().padding(.top, 14)
                if a.dettagliAccesso { CopiaDettagli(a: a) }
            }
            Spacer(minLength: 16)
            Text(a.google ? T("L'accesso a Google avviene solo nel tuo browser: qui non serve la password. Programma indipendente, non realizzato da Google.")
                 : T("La password viene inviata soltanto ad Apple e non viene salvata su questo computer. Alla chiusura l'accesso viene cancellato, se non scegli di ricordare l'account. Programma indipendente, non realizzato da Apple.")).corpo(12.5)
        }
        .onAppear { fuoco = a.email.isEmpty ? .email : .password }
        .task(id: a.email) { // quando si smette di scrivere
            if (try? await Task.sleep(nanoseconds: 800_000_000)) != nil { await elenco.riconosciDominio(a) }
        }
    }

    private func accedi() { Task { await a.accedi() } }
}

private struct Attesa: View {
    let testo: String
    init(_ t: String) { testo = t }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) { ProgressView().controlSize(.small).accessibilityHidden(true); Text(testo).corpo() }.padding(.top, 14)
    }
}

private struct CopiaDettagli: View {
    let a: Account
    var body: some View {
        Button(T("Copia dettagli tecnici")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(a.dettagliTecnici, forType: .string) }.buttonStyle(.collegamento)
    }
}

private struct Kofi: View {
    @State private var sopra = false
    var body: some View {
        Button { apri(kofi) } label: {
            Image(nsImage: logoKofi).padding(7).background(RoundedRectangle(cornerRadius: 7).fill(sopra ? Tinta.sopra : .clear)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { sopra = $0 }
        .overlay(alignment: .topTrailing) {
            if sopra {
                Text(T("Sostieni il progetto!")).font(.system(size: 12)).fixedSize().padding(.horizontal, 9).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Tinta.campo)).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Tinta.riga)).offset(y: 44).allowsHitTesting(false)
            }
        }
        .accessibilityLabel(T("Sostieni il progetto!"))
    }
}

private struct PaginaCodice: View {
    @ObservedObject var a: Account
    @FocusState private var fuoco: Bool

    var body: some View {
        let attesa = a.attesaCodice != nil
        VStack(alignment: .leading, spacing: 0) {
            Passo_(2, T("Inserisci il codice di verifica")).padding(.bottom, 8)
            Text(a.istruzioniCodice).corpo()
            TextField("", text: Binding(get: { a.codice }, set: { a.codice = String($0.filter { ("0"..."9").contains($0) }.prefix(6)) }))
                .font(.system(size: 32, weight: .semibold, design: .monospaced)).multilineTextAlignment(.center).focused($fuoco).campo(alto: 62, attivo: fuoco).padding(.top, 18)
                .disabled(attesa || a.soloScelta).accessibilityLabel(T("Codice di verifica a sei cifre")).onSubmit(a.inviaCodice)
            if let e = a.erroreCodice { Text(e).errore().padding(.top, 10) }
            Button(T("Verifica"), action: a.inviaCodice).buttonStyle(.primario).padding(.top, 18).disabled(attesa || a.soloScelta)
            if let t = a.attesaCodice { Attesa(t) }
            if !a.telefoni.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text(T("Il codice non arriva?")).etichetta()
                    ForEach(a.telefoni) { t in Button(T("Invia un SMS al numero ") + t.numero) { a.inviaSms(t) }.buttonStyle(.collegamento) }
                }
                .padding(.top, 20).disabled(attesa)
            }
            Button(T("Torna all'accesso")) { Task { await a.tornaAllAccesso() } }.buttonStyle(.collegamento).padding(.top, 10)
            Spacer(minLength: 0)
        }
        .onAppear { fuoco = true }
        .onChange(of: attesa) { if !$0 { fuoco = true } }
    }
}

/// Indirizzo dell'account e, accanto, il modo per uscirne.
private struct Intestazione: View {
    let elenco: Elenco
    @ObservedObject var a: Account
    var body: some View {
        HStack {
            Text(a.email).foregroundColor(Tinta.tenue).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 12)
            Esci(elenco: elenco, a: a)
        }
    }
}

private struct Esci: View {
    let elenco: Elenco, a: Account
    var body: some View { Button(a.daTelefono ? T("Togli dall'elenco") : T("Esci dall'account")) { Task { await elenco.togli(a) } }.buttonStyle(.collegamento) }
}

private struct PaginaEsportazione: View {
    @ObservedObject var elenco: Elenco
    @ObservedObject var a: Account

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Passo_(2, T("Esporta da Google Foto"))
            Intestazione(elenco: elenco, a: a)
            VStack(alignment: .leading, spacing: 6) {
                Text(T("1. Apri Google Takeout e accedi: trovi già selezionato solo Google Foto.")).corpo()
                Text(T("2. Scegli il formato .zip e la dimensione 50 GB, poi crea l'esportazione.")).corpo()
                Text(T("3. Google ti scrive quando è pronta, dopo minuti o giorni. Scarica tutti i file nella cartella Download: li trovo da solo, anche se Safari li apre e lascia le cartelle \"Takeout\".")).corpo()
            }
            .padding(.top, 12)
            Button(T("Apri Google Takeout")) { apri("https://takeout.google.com/settings/takeout/custom/photos") }.buttonStyle(.secondario).padding(.top, 16).padding(.bottom, 18)
            Text(T("File dell'esportazione")).etichetta()
            Text(trovati).corpo().lineLimit(3).padding(.top, 4)
            Button(T("Scegli i file…"), action: scegli).buttonStyle(.collegamento)
            if let e = a.erroreEsportazione { Text(e).errore().padding(.top, 4) }
            Spacer(minLength: 16)
            Button(T("Usa questi file")) { Task { await a.usaFile() } }.buttonStyle(.primario).disabled(a.file.isEmpty)
        }
    }

    private var trovati: String {
        if !a.file.isEmpty { return (a.file.count == 1 ? T("1 file: ") : N(a.file.count) + T(" file: ")) + a.file.map { ($0 as NSString).lastPathComponent }.joined(separator: ", ") }
        return elenco.piuGoogle ? T("Ci sono più account Google: scegli tu i file di questo.") : T("Nessuno, per ora. Puoi lasciare il programma in background: ti avviso quando li trovo.")
    }

    private func scegli() {
        let p = NSOpenPanel()
        p.message = T("Scegli i file .zip o le cartelle \"Takeout\" dell'esportazione.")
        p.allowedContentTypes = [.zip, .folder]
        p.canChooseDirectories = true
        p.allowsMultipleSelection = true
        p.directoryURL = Takeout.cartellaDownload
        p.beginSheetModal(for: NSApp.keyWindow ?? NSApp.windows[0]) { if $0 == .OK { a.scegliFile(p.urls.map(\.path)) } }
    }
}

private struct PaginaTelefono: View {
    let elenco: Elenco
    @ObservedObject var a: Account

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Passo_(2, T("Collega il telefono")).padding(.bottom, 8)
            Text(T("Collegalo al computer con il cavo e sbloccalo. Lo trovo da solo.")).corpo()
            Text(verbatim: "iPhone").etichetta().padding(.top, 16).padding(.bottom, 2)
            Text(T("Tocca \"Autorizza\" quando chiede se fidarsi di questo computer. I file arrivano in formato originale.")).corpo()
            Text(verbatim: "Android").etichetta().padding(.top, 14).padding(.bottom, 2)
            Text(T("Apri la notifica della connessione USB e scegli \"Trasferimento foto\" o \"PTP\": con \"Trasferimento di file\" il Mac non lo vede. Alcuni telefoni così mostrano solo le foto della fotocamera, non quelle di WhatsApp.")).corpo()
            Text(T("Telefono collegato")).etichetta().padding(.top, 22).padding(.bottom, 4)
            Text(a.statoTelefono ?? T("Cerco il telefono…")).corpo()
            ForEach(a.telefoniLiberi) { d in Button(T("Importa da ") + d.nome) { Task { await elenco.importa(d, da: a) } }.buttonStyle(.primario).padding(.top, 10) }
            if let e = a.erroreEsportazione { Text(e).errore().padding(.top, 10) }
            Button(a.idTelefono == nil ? T("Annulla") : T("Togli dall'elenco")) { Task { await elenco.togli(a) } }.buttonStyle(.collegamento).padding(.top, 12)
            Spacer(minLength: 0)
        }
    }
}

private struct PaginaRiepilogo: View {
    @ObservedObject var elenco: Elenco
    let pannelli: Pannelli
    @ObservedObject var a: Account
    @FocusState private var fuoco: Bool
    @State private var info = ""
    private static let intervalli = [(0, "Mai"), (30, "Ogni 30 minuti"), (60, "Ogni ora"), (360, "Ogni 6 ore"), (1440, "Ogni giorno")]

    private var filtrato: Bool { !a.daImportare && (a.scelte.tipo != .tutto || a.scelte.dal != nil || a.scelte.al != nil) }

    var body: some View {
        let pronto = a.totale >= 0, divisi = pronto && a.video >= 0 && a.video <= a.totale, ignoto = a.conteggiChiusi ? T("n.d.") : "…"
        VStack(alignment: .leading, spacing: 0) {
            Passo_(3, !pronto ? T("Conto foto e video…") : a.totale == 0 ? T("Nessuna foto su iCloud") : a.daImportare ? T("Pronto a importare") : T("Pronto a scaricare"))
            Intestazione(elenco: elenco, a: a)
            HStack(alignment: .top) {
                Numero(pronto ? N(a.totale) : "…", T("in totale"))
                Numero(divisi ? N(a.totale - a.video) : ignoto, T("foto"))
                Numero(divisi ? N(a.video) : ignoto, T("video"))
            }
            .padding(.top, 18).padding(.bottom, 20)
            Text(T("Dove salvare le foto")).etichetta().padding(.bottom, 6)
            HStack(spacing: 8) {
                TextField("", text: $a.destinazione).font(.system(size: 15)).focused($fuoco).campo(attivo: fuoco).accessibilityLabel(T("Cartella di destinazione"))
                Button(T("Sfoglia…"), action: sfoglia).buttonStyle(.secondario).fixedSize()
            }
            Text(info).corpo().padding(.top, 7)
            if !a.daImportare {
                HStack {
                    Text(T("Cerca foto nuove")).etichetta()
                    Picker("", selection: $a.minuti) { ForEach(Self.intervalli, id: \.0) { i in Text(T(i.1)).tag(i.0) } }.labelsHidden().tint(Tinta.link).controlSize(.large).accessibilityLabel(T("Cerca foto nuove"))
                }
                .padding(.top, 14)
            }
            if !a.daTelefono {
                HStack(spacing: 12) {
                    Button(T("Opzioni")) { pannelli.aperto = .opzioni; Task { await a.leggiElenchi() } }.buttonStyle(.collegamento)
                    Text(riassunto).foregroundColor(Tinta.tenue).lineLimit(1)
                }
                .padding(.top, 8)
            }
            if let n = a.notaRiepilogo ?? (filtrato ? T("I numeri qui sopra non tengono conto di tipo e date: scarico solo quello che corrisponde.") : nil) { Text(n).corpo().padding(.top, 12) }
            if a.google { Button(T("Cambia i file dell'esportazione")) { a.cambiaFile() }.buttonStyle(.collegamento) }
            if let e = a.erroreRiepilogo { Text(e).errore().padding(.top, 10) }
            Spacer(minLength: 16)
            HStack(spacing: 8) {
                Button(pulsante) { Task { await a.scarica() } }.buttonStyle(.primario).disabled(!a.pronto)
                if elenco.pronti > 1 { Button(T("Scarica tutti (") + "\(elenco.pronti))") { elenco.scaricaTutti() }.buttonStyle(.secondario).fixedSize() }
            }
        }
        .task(id: a.destinazione) {
            let p = Account.percorso(a.destinazione)
            info = await Task.detached { Self.informazioni(p) }.value
        }
    }

    private var pulsante: String {
        if elenco.pronti > 1 { return (a.daImportare ? T("Importa ") : T("Scarica ")) + T("solo questo") }
        return a.daImportare ? T("Importa ") + T("tutto") : filtrato || !a.scelte.tuttaLaLibreria ? T("Scarica") : T("Scarica tutto")
    }

    private var riassunto: String {
        let s = a.scelte
        if a.daImportare { return s.automatico ? T("Importo da solo le nuove esportazioni") : "" }
        var parti = [[T("Foto e video"), T("Solo foto"), T("Solo video")][s.tipo.rawValue]]
        if let d = s.dal { parti.append(T("dal ") + Giorno.breve(d)) }
        if let d = s.al { parti.append(T("al ") + Giorno.breve(d)) }
        if !s.tuttaLaLibreria { parti += s.fonti.map { nomeFonte(a, $0) } }
        return parti.joined(separator: ", ")
    }

    private nonisolated static func informazioni(_ p: String) -> String {
        guard p.hasPrefix("/") else { return "" }
        var u = URL(fileURLWithPath: p)
        let piena = ((try? FileManager.default.contentsOfDirectory(atPath: p)) ?? []).contains { !$0.hasPrefix(".") }
        while u.path != "/", !FileManager.default.fileExists(atPath: u.path) { u.deleteLastPathComponent() } // la cartella può non esserci ancora
        return (Account.spazioLibero(u).map { T("Spazio libero: ") + Account.giga($0) + "." } ?? "") + (piena ? T(" La cartella contiene già dei file: quelli già scaricati vengono saltati.") : "")
    }

    private func sfoglia() {
        let p = NSOpenPanel()
        p.message = T("Dove salvare le foto")
        p.canChooseFiles = false
        p.canChooseDirectories = true
        p.canCreateDirectories = true
        var u = URL(fileURLWithPath: Account.percorso(a.destinazione))
        while u.path != "/", !FileManager.default.fileExists(atPath: u.path) { u.deleteLastPathComponent() }
        p.directoryURL = u
        p.beginSheetModal(for: NSApp.keyWindow ?? NSApp.windows[0]) { if $0 == .OK, let u = p.url { a.destinazione = u.path } }
    }
}

private struct Numero: View {
    let n: String, che: String
    init(_ n: String, _ c: String) { self.n = n; che = c }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) { Text(n).font(.system(size: 30, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6); Text(che).corpo() }
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

private struct PaginaDownload: View {
    let elenco: Elenco
    @ObservedObject var a: Account

    var body: some View {
        let fermo = a.esito == .fermo || a.esito == .incompleto, importato = a.daImportare && a.esito == .finito
        VStack(alignment: .leading, spacing: 0) {
            Passo_(4, a.titolo)
            Text(a.email).foregroundColor(Tinta.tenue).lineLimit(1).truncationMode(.middle).padding(.top, 2).padding(.bottom, 16)
            Text(N(a.contati)).font(.system(size: 30, weight: .semibold)).monospacedDigit()
            Text(T("elementi controllati su ") + N(a.daContare)).corpo()
            Barra(percento: a.percento, alta: 10).padding(.top, 16).padding(.bottom, 20)
            Text(a.fileCorrente.isEmpty ? " " : a.fileCorrente).lineLimit(1).truncationMode(.middle)
            Text(T("File salvati ora: ") + N(a.salvati) + (a.falliti > 0 ? T("   Non riusciti: ") + N(a.falliti) : "")).corpo().padding(.top, 4)
            if let n = a.nota { Text(n).lineSpacing(3).fixedSize(horizontal: false, vertical: true).padding(.top, 14) }
            if a.dettagliDownload { CopiaDettagli(a: a) }
            if fermo || importato { Esci(elenco: elenco, a: a) }
            Spacer(minLength: 16)
            HStack(spacing: 8) {
                Button(fermo ? T("Riprendi") : T("Apri cartella")) { if fermo { Task { await a.scarica() } } else { NSWorkspace.shared.open(URL(fileURLWithPath: a.cartella)) } }
                    .buttonStyle(.primario).disabled(a.inAvvio)
                Button(fermo ? T("Cambia cartella") : importato ? a.google ? T("Importa altri file") : T("Importa di nuovo") : a.esito == .finito ? T("Esci dall'account") : T("Ferma")) {
                    if fermo { a.cambiaCartella() } else if importato { a.cambiaFile() } else if a.esito == .finito { Task { await elenco.togli(a) } } else { Task { await a.ferma() } }
                }
                .buttonStyle(.secondario).disabled(a.esito == .inFermata)
            }
        }
    }
}

// MARK: opzioni dell'account

@MainActor private func nomeFonte(_ a: Account, _ f: String) -> String {
    if f.isEmpty { return T("Tutta la libreria personale") }
    if f.hasPrefix(Scelte.libreria) {
        let l = a.librerie ?? [], i = l.firstIndex(of: String(f.dropFirst(Scelte.libreria.count)))
        return T("Libreria condivisa") + (l.count > 1 && i != nil ? " \(i! + 1)" : "")
    }
    let nome = String(f.dropFirst(Scelte.album.count))
    // le cartelle di Apple, che icloudpd chiama in inglese
    let note = ["Videos": T("Video"), "Favorites": T("Preferiti"), "Screenshots": T("Schermate"), "Panoramas": T("Panoramiche"), "Bursts": T("Sequenze"), "Slo-mo": T("Rallentatore"), "Hidden": T("Nascosti")]
    return T("Album ") + (note[nome] ?? nome)
}

private struct PannelloOpzioni: View {
    let pannelli: Pannelli
    @ObservedObject var a: Account
    @State private var nuove = Scelte()
    @State private var fonti: Set<String> = []
    @State private var errore: String?

    private var tutte: [String] {
        let t = [""] + (a.librerie ?? []).map { Scelte.libreria + $0 } + (a.album ?? []).map { Scelte.album + $0 }
        return t + a.scelte.fonti.filter { !t.contains($0) } // scelte in passato e non più presenti, per poterle togliere
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(T("Opzioni")).titolo(21)
            if a.google {
                Toggle(T("Importa da solo le nuove esportazioni che trova in Download"), isOn: $nuove.automatico).toggleStyle(.checkbox).padding(.top, 14)
            } else {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(T("Che cosa scaricare")).etichetta()
                        Picker("", selection: $nuove.tipo) {
                            Text(T("Foto e video")).tag(Tipo.tutto)
                            Text(T("Solo foto")).tag(Tipo.soloFoto)
                            Text(T("Solo video")).tag(Tipo.soloVideo)
                        }
                        .labelsHidden().tint(Tinta.link).accessibilityLabel(T("Che cosa scaricare"))
                    }
                    Data_(nome: T("Dal giorno"), giorno: $nuove.dal)
                    Data_(nome: T("Al giorno"), giorno: $nuove.al)
                }
                .padding(.top, 14)
                Text(T("Da dove")).etichetta().padding(.top, 14).padding(.bottom, 6)
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(tutte, id: \.self) { f in
                            Toggle(isOn: Binding(get: { fonti.contains(f) }, set: { if $0 { fonti.insert(f) } else { fonti.remove(f) } })) { Text(nomeFonte(a, f)).lineLimit(1) }.toggleStyle(.checkbox)
                        }
                    }
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 138).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Tinta.riga))
                Text(a.letturaElenchi ? T("Leggo librerie condivise e album…") : a.erroreElenchi ?? " ").corpo(12.5).padding(.top, 6)
            }
            Toggle(a.google ? T("Scrivi data, posizione e descrizione nelle foto JPEG che non le hanno") : T("Scrivi la data di scatto nelle foto JPEG che non l'hanno"), isOn: $nuove.completa).toggleStyle(.checkbox).padding(.top, 12)
            if let errore { Text(errore).errore().padding(.top, 10) }
            HStack(spacing: 8) {
                Button(T("Applica"), action: applica).buttonStyle(.primario).keyboardShortcut(.defaultAction)
                Button(T("Annulla")) { chiudi(nil) }.buttonStyle(.secondario).keyboardShortcut(.cancelAction)
            }
            .padding(.top, 18)
        }
        .onAppear { nuove = a.scelte; fonti = Set(a.scelte.fonti) }
    }

    private func applica() {
        nuove.fonti = tutte.filter(fonti.contains)
        if a.google { nuove.fonti = a.scelte.fonti }
        errore = nuove.dal != nil && nuove.al != nil && nuove.dal! > nuove.al! ? T("La prima data viene dopo la seconda.") : nuove.fonti.isEmpty ? T("Scegli da dove scaricare.") : nil
        if errore == nil { chiudi(nuove) }
    }

    private func chiudi(_ s: Scelte?) {
        pannelli.aperto = nil
        Task { await a.scegli(s) }
    }
}

/// Un giorno facoltativo.
private struct Data_: View {
    let nome: String
    @Binding var giorno: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { giorno != nil }, set: { giorno = $0 ? Giorno.iso(Date()) : nil })) { Text(nome).etichetta() }.toggleStyle(.checkbox)
            DatePicker("", selection: Binding(get: { giorno.flatMap(Giorno.data) ?? Date() }, set: { giorno = Giorno.iso($0) }), displayedComponents: .date)
                .labelsHidden().datePickerStyle(.field).environment(\.locale, Testi.locale).opacity(giorno == nil ? 0 : 1).disabled(giorno == nil).accessibilityLabel(nome)
        }
        .frame(width: 120, alignment: .leading)
    }
}

// MARK: impostazioni del programma

private struct PannelloImpostazioni: View {
    @ObservedObject var pannelli: Pannelli
    @State private var avvio = Avvio.attivo
    @State private var erroreAvvio = false
    @State private var cambiata = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(T("Impostazioni")).titolo(21)
            Toggle(isOn: Binding(get: { avvio }, set: { erroreAvvio = !Avvio.imposta($0); avvio = Avvio.attivo })) {
                Text(T("Apri all'accesso al Mac, in background, e riprendi i download interrotti degli account ricordati")).fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(.checkbox).padding(.top, 16)
            if erroreAvvio { Text(T("Il Mac non permette l'apertura all'accesso. Controlla Impostazioni di Sistema > Generali > Elementi login.")).errore().padding(.top, 6) }
            Text(T("Aspetto")).etichetta().padding(.top, 16).padding(.bottom, 6)
            Picker("", selection: $pannelli.impostazioni.tema) {
                Text(T("Come il Mac")).tag("")
                Text(T("Chiaro")).tag("chiaro")
                Text(T("Scuro")).tag("scuro")
            }
            .labelsHidden().tint(Tinta.link).accessibilityLabel(T("Aspetto")).onChange(of: pannelli.impostazioni.tema, perform: aspetto)
            Text(T("Lingua")).etichetta().padding(.top, 14).padding(.bottom, 6)
            Picker("", selection: $pannelli.impostazioni.lingua) {
                Text(T("Come il Mac")).tag("")
                Text(verbatim: "Italiano").tag("it")
                Text(verbatim: "English").tag("en")
            }
            .labelsHidden().tint(Tinta.link).accessibilityLabel(T("Lingua")).onChange(of: pannelli.impostazioni.lingua) { l in
                cambiata = true
                // vale anche per le finestre del sistema, come quella per scegliere i file
                if l.isEmpty { UserDefaults.standard.removeObject(forKey: "AppleLanguages") } else { UserDefaults.standard.set([l], forKey: "AppleLanguages") }
            }
            if cambiata { Text(T("La lingua cambia alla prossima apertura.")).corpo(12.5).padding(.top, 6) }
            Button(T("Apri il registro")) { NSWorkspace.shared.open(Registro.file) }.buttonStyle(.collegamento).padding(.top, 12).disabled(!FileManager.default.fileExists(atPath: Registro.file.path))
            Text(T("Versione ") + Aggiornamenti.attuale).corpo(12.5).padding(.top, 2)
            Text(T("Sostieni il progetto")).etichetta().padding(.top, 18).padding(.bottom, 4)
            Text(T("Il programma è gratis. Se ti è utile, puoi offrire un caffè a chi lo sviluppa.")).corpo(12.5)
            Button(T("Dona su Ko-fi")) { apri(kofi) }.buttonStyle(.collegamento).padding(.top, 4)
            Button(T("Fatto")) { pannelli.aperto = nil }.buttonStyle(.primario).keyboardShortcut(.cancelAction).padding(.top, 18)
        }
    }
}

func aspetto(_ tema: String) { NSApp.appearance = tema.isEmpty ? nil : NSAppearance(named: tema == "scuro" ? .darkAqua : .aqua) }

// MARK: richiesta alla chiusura

private struct PannelloChiusura: View {
    @ObservedObject var elenco: Elenco
    let pannelli: Pannelli
    var body: some View {
        let n = elenco.inCorso
        VStack(alignment: .leading, spacing: 0) {
            Text(T("Chiudere il programma?")).titolo(21)
            Text((n == 0 ? "" : n == 1 ? T("Un download è ancora in corso. ") : N(n) + T(" download sono ancora in corso. "))
                 + T("In background il programma continua a lavorare e resta nel Dock: un clic sull'icona lo riapre.")
                 + (n == 0 ? "" : T(" Se lo chiudi del tutto, gli account ricordati riprendono da soli alla prossima apertura; per gli altri scegli le stesse cartelle."))).corpo().padding(.top, 8).padding(.bottom, 20)
            Button(T("Tieni in background")) { pannelli.aperto = nil; pannelli.nascondi() }.buttonStyle(.primario).keyboardShortcut(.defaultAction)
            Button(T("Chiudi del tutto")) { pannelli.esci() }.buttonStyle(.secondario).padding(.top, 8)
            Button(T("Annulla")) { pannelli.aperto = nil }.buttonStyle(.collegamento).keyboardShortcut(.cancelAction).frame(maxWidth: .infinity).padding(.top, 8)
        }
    }
}
