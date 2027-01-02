import Foundation

/// Una esecuzione di icloudpd. Password e codice passano solo dal suo standard input, mai dalla riga di comando:
/// non serve nessuna porta locale, quindi i motori di più account lavorano insieme.
/// Gli eventi arrivano sul thread principale, nell'ordine in cui il motore li ha scritti.
final class Motore {
    private let processo = Process(), ingresso = Pipe(), uscita = Pipe(), errori = Pipe()
    private let sessione: URL
    private static let rxBarra = Rx(#"(\d+)/(\d+) \["#)

    var riga: ((String) -> Void)?
    /// Domanda in attesa di risposta, senza a capo.
    var domanda: ((String) -> Void)?
    var chiedePassword: (() -> Void)?
    /// Elementi controllati e totale della fonte in corso.
    var avanzamento: ((Int, Int) -> Void)?
    var fine: ((Int32) -> Void)?

    static let eseguibile: URL = {
        var motore = Bundle.main.resourceURL!.appendingPathComponent("icloudpd")
        #if PROVA
        if let finto = ambiente["FINTO_MOTORE"] { motore = URL(fileURLWithPath: finto) }
        #endif
        guard getxattr(motore.path, "com.apple.quarantine", nil, 0, 0, 0) >= 0, let contenuto = try? Data(contentsOf: motore) else { return motore }
        // L'utente ha già approvato il programma scaricato da Internet, ma macOS fermerebbe il motore al suo interno: se ne usa una copia.
        let copia = Dati.cartella.appendingPathComponent("icloudpd")
        if (try? Data(contentsOf: copia)) != contenuto, (try? contenuto.write(to: copia, options: .atomic)) == nil { return motore }
        chmod(copia.path, 0o700)
        return copia
    }()

    /// Motori rimasti dopo una chiusura brusca del programma, che è unico: nessun altro li sta usando.
    static func chiudiOrfani() {
        let nostro = eseguibile.resolvingSymlinksInPath().path
        var pid = [pid_t](repeating: 0, count: 16384)
        let n = Int(proc_listallpids(&pid, Int32(pid.count * MemoryLayout<pid_t>.size)))
        var b = [CChar](repeating: 0, count: 4096)
        for p in pid.prefix(max(0, n)) where p > 0 && proc_pidpath(p, &b, UInt32(b.count)) > 0 && String(cString: b) == nostro { kill(p, SIGKILL) }
    }

    init(argomenti: [String], sessione: URL, temporanea: URL) {
        self.sessione = sessione
        processo.executableURL = Self.eseguibile
        processo.arguments = argomenti
        processo.currentDirectoryURL = temporanea
        processo.environment = ProcessInfo.processInfo.environment.merging(
            ["TMPDIR": temporanea.path, "PYTHONUTF8": "1", "FORCE_TQDM": "1", "COLUMNS": "80"]) { $1 } // FORCE_TQDM: l'avanzamento si legge dalla barra
        processo.standardInput = ingresso
        processo.standardOutput = uscita
        processo.standardError = errori
    }

    func avvia() throws {
        signal(SIGPIPE, SIG_IGN) // il motore può uscire mentre gli si risponde
        let tutti = DispatchGroup()
        for p in [uscita, errori] {
            tutti.enter()
            var resto = Data()
            p.fileHandleForReading.readabilityHandler = { [weak self] f in
                let d = f.availableData
                if d.isEmpty {
                    f.readabilityHandler = nil
                    if !resto.isEmpty { self?.emetti(resto, intera: true) }
                    tutti.leave()
                    return
                }
                resto.append(d)
                while let i = resto.firstIndex(where: { $0 == 10 || $0 == 13 }) {
                    if i > resto.startIndex { self?.emetti(resto[..<i], intera: true) }
                    resto = Data(resto[(i + 1)...])
                }
                if !resto.isEmpty, self?.emetti(resto, intera: false) == true { resto = Data() }
            }
        }
        tutti.enter()
        processo.terminationHandler = { _ in tutti.leave() }
        do { try processo.run() }
        catch {
            for p in [uscita, errori] { p.fileHandleForReading.readabilityHandler = nil }
            throw error
        }
        tutti.notify(queue: .main) { [self] in fine?(processo.terminationStatus) }
    }

    /// Una riga intera, o quello che c'è finora: in quel caso vero se era una domanda.
    @discardableResult private func emetti(_ d: Data, intera: Bool) -> Bool {
        let t = String(decoding: d, as: UTF8.self)
        if t.contains("%|"), let m = Self.rxBarra.gruppi(t) {
            guard let n = Int(m[1]), let di = Int(m[2]) else { return false }
            DispatchQueue.main.async { [self] in avanzamento?(n, di) }
            return false
        }
        if intera { DispatchQueue.main.async { [self] in riga?(t) }; return false }
        if t.hasPrefix("iCloud Password for "), t.hasSuffix(":") { DispatchQueue.main.async { [self] in chiedePassword?() }; return true }
        if t.hasPrefix("Please "), t.hasSuffix(": ") { DispatchQueue.main.async { [self] in domanda?(t) }; return true }
        return false
    }

    func rispondi(_ testo: String) { try? ingresso.fileHandleForWriting.write(contentsOf: Data((testo + "\n").utf8)) }

    /// Chiude il motore e i suoi figli, mai a metà della scrittura della sessione. Il file in corso riprende la volta dopo.
    /// Gli eventi già partiti arrivano lo stesso: chi li riceve controlla che il motore sia ancora il suo.
    func ferma() {
        let pid = processo.processIdentifier
        guard processo.isRunning, pid > 0 else { return }
        let tutti = getpgid(pid) == pid ? -pid : pid
        for _ in 0..<40 {
            kill(tutti, SIGSTOP)
            usleep(5_000)
            if Sessioni.intatta(sessione) { break }
            kill(tutti, SIGCONT)
            usleep(50_000)
        }
        kill(tutti, SIGKILL)
        processo.waitUntilExit()
    }
}
