import SwiftUI
import UserNotifications

/// Finestra, menu, Dock, avvisi e chiusura.
@MainActor final class Programma: NSObject, NSApplicationDelegate, NSWindowDelegate, UNUserNotificationCenterDelegate {
    private(set) var elenco: Elenco!
    let pannelli = Pannelli()
    private(set) var finestra: NSWindow!
    private var ascolto: Any?
    private var confermato = false
    private var serratura: Int32 = -1

    func applicationDidFinishLaunching(_ notification: Notification) {
        // due copie insieme userebbero le stesse sessioni
        serratura = open(Dati.cartella.appendingPathComponent("aperto").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        if flock(serratura, LOCK_EX | LOCK_NB) != 0 {
            let altro = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "").first { $0 != .current }
            if let u = altro?.bundleURL { NSWorkspace.shared.openApplication(at: u, configuration: .init()) { _, _ in exit(0) } } else { exit(0) }
            return
        }
        var lingua = pannelli.impostazioni.lingua
        #if PROVA
        if lingua.isEmpty { lingua = ambiente["FINTO_LINGUA"] ?? "it" }
        #endif
        Testi.imposta(lingua)
        aspetto(pannelli.impostazioni.tema)
        NSApp.mainMenu = menu()
        UNUserNotificationCenter.current().delegate = self
        elenco = Elenco()
        elenco.avvisa = { [weak self] a, testo in self?.avvisa(a, testo) }
        ascolto = elenco.$percento.removeDuplicates().sink { NSApp.dockTile.badgeLabel = $0.map { "\($0)%" } }
        pannelli.nascondi = { [weak self] in self?.nascondi() }
        pannelli.esci = { [weak self] in self?.confermato = true; NSApp.terminate(nil) }

        finestra = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 640), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        finestra.title = "Media Online Extractor"
        finestra.contentView = NSHostingView(rootView: Principale(elenco: elenco, pannelli: pannelli))
        finestra.contentMinSize = NSSize(width: 900, height: 480)
        finestra.isReleasedWhenClosed = false
        finestra.tabbingMode = .disallowed
        finestra.delegate = self
        finestra.center()
        finestra.setFrameAutosaveName("principale")
        #if PROVA
        Giro.avvia(self)
        #endif
        // aperto dal Mac all'accesso: resta in background
        if CommandLine.arguments.contains(Avvio.inBackground) || NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem { return }
        mostra()
    }

    @objc func mostra() {
        finestra.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { if finestra != nil { mostra() }; return false }

    // MARK: chiusura

    /// La finestra si nasconde e il lavoro continua, come nelle altre app del Mac.
    func windowShouldClose(_ sender: NSWindow) -> Bool { nascondi(); return false }

    private func nascondi() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } // da qui in poi gli avvisi servono
        finestra.orderOut(nil)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let elenco, !elenco.chiuso else { return .terminateNow }
        // spegnimento, riavvio o uscita dall'utente: nessuna domanda
        let spegnimento = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil
        if elenco.inCorso > 0 && !confermato && !spegnimento {
            pannelli.aperto = .chiusura
            mostra()
            return .terminateCancel
        }
        finestra.orderOut(nil)
        Task {
            await elenco.chiudi()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    // MARK: avvisi

    private func avvisa(_ a: Account, _ testo: String) {
        if finestra.isVisible { return }
        let c = UNMutableNotificationContent()
        c.title = a.nome
        c.body = testo
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "\(a.numero)", content: c, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async { await mostra() }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { .banner }

    // MARK: menu

    @objc private func impostazioni() { if pannelli.aperto == nil { pannelli.aperto = .impostazioni }; mostra() }

    private func menu() -> NSMenu {
        func voce(_ t: String, _ a: Selector?, _ tasto: String = "", _ m: NSEvent.ModifierFlags = .command, _ chi: AnyObject? = nil) -> NSMenuItem {
            let v = NSMenuItem(title: T(t), action: a, keyEquivalent: tasto)
            v.keyEquivalentModifierMask = m
            v.target = chi
            return v
        }
        let barra = NSMenu()
        func sotto(_ t: String, _ voci: [NSMenuItem]) -> NSMenu {
            let m = NSMenu(title: T(t)), v = NSMenuItem()
            m.items = voci
            v.submenu = m
            barra.addItem(v)
            return m
        }
        _ = sotto("Media Online Extractor", [
            voce("Informazioni su Media Online Extractor", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), .separator(),
            voce("Impostazioni…", #selector(impostazioni), ",", .command, self), .separator(),
            voce("Nascondi Media Online Extractor", #selector(NSApplication.hide(_:)), "h"), voce("Nascondi altre", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]), .separator(),
            voce("Esci da Media Online Extractor", #selector(NSApplication.terminate(_:)), "q")])
        _ = sotto("Modifica", [
            voce("Annulla modifica", Selector(("undo:")), "z"), voce("Ripristina", Selector(("redo:")), "z", [.command, .shift]), .separator(),
            voce("Taglia", #selector(NSText.cut(_:)), "x"), voce("Copia", #selector(NSText.copy(_:)), "c"), voce("Incolla", #selector(NSText.paste(_:)), "v"), voce("Seleziona tutto", #selector(NSText.selectAll(_:)), "a")])
        NSApp.windowsMenu = sotto("Finestra", [
            voce("Mostra la finestra", #selector(mostra), "0", .command, self), voce("Riduci a icona", #selector(NSWindow.performMiniaturize(_:)), "m"), voce("Chiudi", #selector(NSWindow.performClose(_:)), "w")])
        return barra
    }
}

let programma = MainActor.assumeIsolated { Programma() }
NSApplication.shared.delegate = programma
NSApplication.shared.run()
