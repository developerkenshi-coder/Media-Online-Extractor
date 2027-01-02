import CryptoKit
import Foundation
import ServiceManagement

enum Servizio: String, Codable { case icloud, google, telefono }
enum Tipo: Int, Codable { case tutto, soloFoto, soloVideo }

/// Che cosa scaricare di un account.
struct Scelte: Codable, Equatable {
    static let libreria = "lib:", album = "alb:"
    var tipo = Tipo.tutto
    /// Giorni nel formato aaaa-mm-gg, compresi; nil senza limite.
    var dal: String?, al: String?
    /// "" per tutta la libreria personale, "lib:nome" per una condivisa, "alb:nome" per un album.
    var fonti = [""]
    /// Scrive nei JPEG data, posizione e descrizione quando mancano.
    var completa = true
    /// Google: importa da sé le esportazioni nuove.
    var automatico = false
    var tuttaLaLibreria: Bool { fonti == [""] }
}

/// Quello che si conserva di un account ricordato. La password non c'è, di proposito.
struct Ricordo: Codable, Equatable {
    var numero: Int
    var email: String
    var servizio: Servizio
    var destinazione = ""
    var minuti = 0
    var scelte = Scelte()
    var adp = false, riprendi = false
    var file: [String]?
    var idTelefono: String?
}

struct Impostazioni: Codable {
    /// "" come il Mac, "chiaro" o "scuro".
    var tema = ""
    /// "" come il Mac, "it" o "en".
    var lingua = ""
}

#if PROVA
var ambiente: [String: String] { ProcessInfo.processInfo.environment }
#endif

enum Dati {
    /// Cartella del programma, leggibile solo da questo utente.
    static let cartella: URL = {
        var c = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Media Online Extractor")
        #if PROVA
        c = URL(fileURLWithPath: ambiente["FINTO_DATI"]!) // la prova non tocca i dati veri
        #endif
        try? FileManager.default.createDirectory(at: c, withIntermediateDirectories: true)
        chmod(c.path, 0o700)
        return c
    }()

    static func leggi<V: Decodable>(_ nome: String) -> V? {
        (try? Data(contentsOf: cartella.appendingPathComponent(nome))).flatMap { try? JSONDecoder().decode(V.self, from: $0) }
    }

    static func scrivi<V: Encodable>(_ v: V, _ nome: String) -> Bool {
        guard let d = try? JSONEncoder().encode(v) else { return false }
        return (try? d.write(to: cartella.appendingPathComponent(nome), options: .atomic)) != nil
    }

    static func ricordi(massimo: Int) -> [Ricordo] {
        var visti = Set<Int>()
        return (leggi("account.json") as [Ricordo]? ?? []).filter { (1...massimo).contains($0.numero) && !$0.email.isEmpty && visti.insert($0.numero).inserted }
    }
}

/// Registro su file, per capire che cosa è successo mentre nessuno guardava.
enum Registro {
    static let file = Dati.cartella.appendingPathComponent("registro.txt")
    private static let coda = DispatchQueue(label: "registro")

    static func scrivi(_ account: Int, _ riga: String) {
        let quando = Date().formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().time(includingFractionalSeconds: false).dateTimeSeparator(.space))
        coda.async {
            let fm = FileManager.default
            if let peso = (try? fm.attributesOfItem(atPath: file.path))?[.size] as? Int, peso > 5_000_000 {
                let vecchio = file.path + ".vecchio"
                try? fm.removeItem(atPath: vecchio)
                try? fm.moveItem(atPath: file.path, toPath: vecchio)
            }
            if !fm.fileExists(atPath: file.path) { fm.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
            guard let f = try? FileHandle(forWritingTo: file) else { return } // il registro non deve mai fermare un download
            defer { try? f.close() }
            _ = try? f.seekToEnd()
            try? f.write(contentsOf: Data("\(quando) [\(account)] \(riga)\n".utf8))
        }
    }

    static func attendi() { coda.sync {} }
}

/// Sessione Apple di ogni account. È in chiaro solo mentre un motore la usa: a riposo resta un file cifrato con una
/// chiave del Portachiavi. Se c'è il file cifrato vale quello, altrimenti la cartella.
final class Sessioni {
    private let blocco = NSRecursiveLock()
    private let fm = FileManager.default

    func cartella(_ n: Int) -> URL { Dati.cartella.appendingPathComponent("account\(n)") }
    private func cifrata(_ n: Int) -> URL { Dati.cartella.appendingPathComponent("account\(n).dat") }

    func prepara(_ n: Int) throws {
        blocco.lock(); defer { blocco.unlock() }
        if fm.fileExists(atPath: cifrata(n).path) {
            try? fm.removeItem(at: cartella(n))
            decifra(n)
            try? fm.removeItem(at: cifrata(n)) // illeggibile: si accede di nuovo
        }
        try fm.createDirectory(at: cartella(n), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    func cancella(_ n: Int) {
        blocco.lock(); defer { blocco.unlock() }
        try? fm.removeItem(at: cartella(n))
        try? fm.removeItem(at: cifrata(n))
    }

    /// Della sessione resta solo la copia cifrata. Se non ci riesce resta la cartella: meglio che perdere l'accesso.
    func cifra(_ n: Int) {
        blocco.lock(); defer { blocco.unlock() }
        guard let nomi = try? fm.contentsOfDirectory(atPath: cartella(n).path) else { return }
        var contenuto: [String: Data] = [:]
        for nome in nomi {
            guard let d = try? Data(contentsOf: cartella(n).appendingPathComponent(nome)) else { return }
            contenuto[nome] = d
        }
        guard let chiave = Self.chiave(), let chiaro = try? PropertyListEncoder().encode(contenuto),
              let chiuso = try? AES.GCM.seal(chiaro, using: chiave).combined,
              (try? chiuso.write(to: cifrata(n), options: .atomic)) != nil else { return }
        chmod(cifrata(n).path, 0o600)
        try? fm.removeItem(at: cartella(n))
    }

    private func decifra(_ n: Int) {
        guard let chiuso = try? Data(contentsOf: cifrata(n)), let chiave = Self.chiave(),
              let chiaro = try? AES.GCM.open(AES.GCM.SealedBox(combined: chiuso), using: chiave),
              let contenuto = try? PropertyListDecoder().decode([String: Data].self, from: chiaro) else { return }
        try? fm.createDirectory(at: cartella(n), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        for (nome, d) in contenuto { try? d.write(to: cartella(n).appendingPathComponent((nome as NSString).lastPathComponent)) }
    }

    /// All'avvio: cifra le sessioni rimaste in chiaro dopo una chiusura brusca e cancella quelle degli account non ricordati.
    func tieni(_ numeri: [Int]) {
        for nome in (try? fm.contentsOfDirectory(atPath: Dati.cartella.path)) ?? [] {
            guard let m = Rx(#"^account(\d+)(\.dat)?$"#).gruppi(nome), let n = Int(m[1]) else { continue }
            if !numeri.contains(n) { cancella(n) } else if m[2].isEmpty {
                if fm.fileExists(atPath: cifrata(n).path) { try? fm.removeItem(at: cartella(n)) } else { cifra(n) }
            }
        }
    }

    /// Vero se nessun file è stato interrotto a metà scrittura: icloudpd li riscrive a ogni risposta di Apple.
    static func intatta(_ cartella: URL) -> Bool {
        for f in (try? FileManager.default.contentsOfDirectory(at: cartella, includingPropertiesForKeys: nil)) ?? [] {
            guard let d = try? Data(contentsOf: f) else { return false }
            if f.pathExtension == "session" { if (try? JSONSerialization.jsonObject(with: d)) == nil { return false } }
            else if d.isEmpty || d.last != 10 { return false } // i cookie finiscono sempre con un a capo
        }
        return true
    }

    private static let chiave: () -> SymmetricKey? = {
        var nota: SymmetricKey?
        return {
            if let nota { return nota }
            var servizio = "Media Online Extractor"
            #if PROVA
            servizio += " Prova " + Dati.cartella.path // le prove girano insieme
            #endif
            let base: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: servizio, kSecAttrAccount: "sessioni"]
            var letto: CFTypeRef?
            let esito = SecItemCopyMatching(base.merging([kSecReturnData: true]) { $1 } as CFDictionary, &letto)
            if esito == errSecSuccess, let d = letto as? Data, d.count == 32 { nota = SymmetricKey(data: d); return nota }
            guard esito == errSecItemNotFound else { return nil }
            let nuova = SymmetricKey(size: .bits256)
            let d = nuova.withUnsafeBytes { Data($0) }
            guard SecItemAdd(base.merging([kSecValueData: d, kSecAttrLabel: servizio]) { $1 } as CFDictionary, nil) == errSecSuccess else { return nil }
            nota = nuova
            return nota
        }
    }()
}

// resolv.h non fa parte dei moduli di Swift
@_silgen_name("res_9_query") private func res_9_query(_ nome: UnsafePointer<CChar>, _ classe: Int32, _ tipo: Int32, _ risposta: UnsafeMutablePointer<UInt8>, _ lunga: Int32) -> Int32
@_silgen_name("res_9_dn_expand") private func res_9_dn_expand(_ inizio: UnsafePointer<UInt8>, _ fine: UnsafePointer<UInt8>, _ nome: UnsafePointer<UInt8>, _ testo: UnsafeMutablePointer<CChar>, _ lungo: Int32) -> Int32

/// Riconosce dal DNS chi gestisce la posta di un dominio. Parte solo il nome del dominio, mai l'indirizzo.
enum Dominio {
    /// Nil se il dominio non è né di Google né di iCloud, o se il DNS non risponde.
    static func riconosci(_ dominio: String) -> Servizio? {
        var b = [UInt8](repeating: 0, count: 8192)
        let n = Int(res_9_query(dominio, 1, 15, &b, Int32(b.count))) // classe Internet, record MX
        guard n > 12, n <= b.count else { return nil }
        var p = 12
        func nome(_ da: inout Int) -> String? {
            var testo = [CChar](repeating: 0, count: 1025)
            let fatti = b.withUnsafeBufferPointer { u in Int(res_9_dn_expand(u.baseAddress!, u.baseAddress! + n, u.baseAddress! + da, &testo, 1025)) }
            guard fatti > 0 else { return nil }
            da += fatti
            return String(cString: testo).lowercased()
        }
        for _ in 0..<(Int(b[4]) << 8 | Int(b[5])) { guard p < n, nome(&p) != nil else { return nil }; p += 4 }
        for _ in 0..<(Int(b[6]) << 8 | Int(b[7])) {
            guard p < n, nome(&p) != nil, p + 10 <= n else { return nil }
            let tipo = Int(b[p]) << 8 | Int(b[p + 1]), lungo = Int(b[p + 8]) << 8 | Int(b[p + 9])
            p += 10
            var q = p + 2
            if tipo == 15, q < n, let server = nome(&q) {
                if server.corrisponde(#"(^|\.)(google|googlemail)\.com$"#) { return .google }
                if server.corrisponde(#"(^|\.)icloud\.com$"#) { return .icloud }
            }
            p += lungo
        }
        return nil
    }
}

enum Aggiornamenti {
    static let pagina = URL(string: "https://github.com/developerkenshi-coder/Media-Online-Extractor/releases/latest")!
    static let attuale = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

    /// La versione pubblicata, se è più recente di questa; altrimenti nil.
    static func cerca() async -> String? {
        var da = "https://api.github.com/repos/developerkenshi-coder/Media-Online-Extractor/releases/latest"
        #if PROVA
        guard let finto = ambiente["FINTO_AGGIORNAMENTO"] else { return nil }
        da = finto
        #endif
        struct Uscita: Decodable { let tag_name: String }
        guard let u = URL(string: da), let (d, _) = try? await URLSession.shared.data(from: u),
              let v = try? JSONDecoder().decode(Uscita.self, from: d).tag_name.trimmingCharacters(in: ["v"]) else { return nil }
        return v.compare(attuale, options: .numeric) == .orderedDescending ? v : nil
    }
}

/// Apertura all'accesso al Mac, per il solo utente corrente.
enum Avvio {
    static let inBackground = "--in-background"
    /// In macOS 12 manca SMAppService: lo stesso si ottiene con un file letto da launchd all'accesso.
    private static var voce: URL {
        var c = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("LaunchAgents")
        #if PROVA
        c = Dati.cartella.appendingPathComponent("LaunchAgents")
        #endif
        return c.appendingPathComponent("io.github.developerkenshi-coder.media-online-extractor.plist")
    }

    static var attivo: Bool {
        if #available(macOS 13, *), !vecchioMac { return SMAppService.mainApp.status == .enabled }
        return FileManager.default.fileExists(atPath: voce.path)
    }

    static func imposta(_ si: Bool) -> Bool {
        do {
            if #available(macOS 13, *), !vecchioMac { if si { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
            else if si {
                try FileManager.default.createDirectory(at: voce.deletingLastPathComponent(), withIntermediateDirectories: true)
                let v: [String: Any] = ["Label": voce.deletingPathExtension().lastPathComponent, "ProgramArguments": [Bundle.main.executablePath!, inBackground], "RunAtLoad": true, "ProcessType": "Interactive"]
                try PropertyListSerialization.data(fromPropertyList: v, format: .xml, options: 0).write(to: voce, options: .atomic)
            } else { try FileManager.default.removeItem(at: voce) }
            return true
        }
        catch { Registro.scrivi(0, "Apertura all'accesso: \(error)"); return false }
    }

    private static var vecchioMac: Bool {
        #if PROVA
        return true // la prova non tocca gli elementi login veri
        #else
        return false
        #endif
    }
}
