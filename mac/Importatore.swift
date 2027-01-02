import Foundation
import os

/// L'importazione si è dovuta fermare; il messaggio è per l'utente.
struct Interrotta: Error { let messaggio: String; init(_ m: String) { messaggio = m } }

/// Espressione regolare senza distinzione tra maiuscole e minuscole.
struct Rx {
    private let r: NSRegularExpression
    init(_ s: String) { r = try! NSRegularExpression(pattern: s, options: .caseInsensitive) }
    /// I gruppi della prima corrispondenza, il primo è tutto il testo trovato; vuoti quelli che mancano.
    func gruppi(_ s: String) -> [String]? { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)).map { Self.gruppi($0, s) } }
    func tutti(_ s: String) -> [[String]] { r.matches(in: s, range: NSRange(s.startIndex..., in: s)).map { Self.gruppi($0, s) } }
    private static func gruppi(_ m: NSTextCheckingResult, _ s: String) -> [String] { (0..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" } }
    func trova(_ s: String) -> Bool { r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
}
extension String {
    func corrisponde(_ rx: String) -> Bool { range(of: rx, options: .regularExpression) != nil }
}

/// Un valore usato da più thread.
final class Protetto<V>: @unchecked Sendable {
    private let blocco = NSLock()
    private var valore: V
    init(_ v: V) { valore = v }
    func withLock<R>(_ f: (inout V) throws -> R) rethrows -> R { blocco.lock(); defer { blocco.unlock() }; return try f(&valore) }
}

/// Copia foto e video in Anno/Mese da una fonte collegata a questo computer: esportazione di Takeout o telefono.
class Importatore {
    struct Conto { var totale = 0, video = 0, fatti = 0, salvati = 0, falliti = 0, file = "", discoPieno = false }

    static let tipiVideo = tipi("mp4 mov m4v avi mkv webm 3gp 3g2 mpg mpeg mpe mts m2ts m2t ts wmv asf flv divx vob mod tod insv 360 mp")
    static let tipiFoto = tipi("jpg jpeg jpe png gif bmp webp heic heif avif jxl tif tiff dng cr2 cr3 crw nef nrw arw srf sr2 orf rw2 raf pef srw rwl raw x3f gpr insp ico")
    private static let parziale = "takeout-part"

    /// Cambia nel thread dell'importazione e si legge dalla finestra.
    private let serratura = Protetto((Conto(), false))
    var conto: Conto { serratura.withLock { $0.0 } }
    func segna(_ f: @Sendable (inout Conto) -> Void) { serratura.withLock { f(&$0.0) } }
    var annullato: Bool { serratura.withLock { $0.1 } }
    func annulla() { serratura.withLock { $0.1 = true } }

    private(set) var errori: [String] = []
    func errore(_ s: String) { errori.append(s) }
    /// Spazio occupato da foto e video una volta copiati.
    var byte: Int64 = 0
    /// Quello che l'utente deve sapere prima di importare.
    var avvertenza: String?
    /// Per il registro: com'è andata la lettura dell'elenco.
    var dettagli: String?
    /// Da aggiungere alla nota quando qualche file non è riuscito.
    var seMancano: String { "" }
    var senzaData = 0
    private var importati = Importati()

    static func tipi(_ elenco: String) -> Set<String> { Set(elenco.split(separator: " ").map(String.init)) }
    static func tipo(_ nome: String) -> String { (nome as NSString).pathExtension.lowercased() }

    /// Legge l'elenco senza copiare nulla.
    func conta() throws {}
    func importa(_ destinazione: URL, completa: Bool) throws {}
    /// A importazione riuscita: fa pulizia e restituisce la nota da mostrare.
    func conclusione() -> String { "" }

    func importa<V>(_ voci: [V], nome: (V) -> String, destinazione: URL, salva: (V) throws -> Void) throws {
        importati = Importati()
        defer { importati.scrivi() }
        // resti di un'interruzione
        if let e = FileManager.default.enumerator(at: destinazione, includingPropertiesForKeys: nil) {
            for case let f as URL in e where f.lastPathComponent.contains("." + Self.parziale) { try? FileManager.default.removeItem(at: f) }
        }
        for v in voci {
            if annullato { return }
            do { try autoreleasepool { try salva(v) } }
            catch is CancellationError { return }
            catch let e as Interrotta { throw e }
            catch {
                errore(nome(v) + ": " + error.localizedDescription)
                if Self.discoPieno(error) { segna { $0.discoPieno = true }; return }
                segna { $0.falliti += 1 }
            }
            segna { $0.fatti += 1 }
        }
    }

    static func discoPieno(_ e: Error) -> Bool {
        let n = e as NSError
        return (n.domain == NSPOSIXErrorDomain && (n.code == Int(ENOSPC) || n.code == Int(EDQUOT))) || (n.domain == NSCocoaErrorDomain && n.code == NSFileWriteOutOfSpaceError)
            || (n.userInfo[NSUnderlyingErrorKey] as? Error).map(discoPieno) == true
    }

    /// Con cartella nil la foto può stare ovunque nella destinazione.
    func giaImportata(_ chiave: String, _ cartella: URL?, _ destinazione: URL) -> Bool {
        importati.trova(chiave, destinazione).contains { cartella == nil || ($0 as NSString).deletingLastPathComponent.lowercased() == cartella!.path.lowercased() }
    }

    /// La copia intatta di questa foto che un'importazione precedente ha lasciato fuori dai mesi.
    func senzaMese(_ chiave: String, _ destinazione: URL) -> String? {
        importati.trova(chiave, destinazione).first { !(($0 as NSString).deletingLastPathComponent as NSString).lastPathComponent.corrisponde(#"^[0-9]{2}$"#) }
    }

    func nuovoParziale(_ destinazione: URL) -> URL { destinazione.appendingPathComponent(UUID().uuidString + "." + Self.parziale) }

    static func cartellaMese(_ destinazione: URL, _ data: Date) -> URL {
        let c = Metadati.calendario.dateComponents([.year, .month], from: data)
        return destinazione.appendingPathComponent(String(format: "%04d", c.year!)).appendingPathComponent(String(format: "%02d", c.month!))
    }

    /// Dà al file copiato data, cartella e nome definitivi, senza mai sovrascriverne un altro.
    func deposita(_ parziale: URL, nome: String, data: Date?, cartella: URL, chiave: String) throws {
        let fm = FileManager.default
        if let data { try? fm.setAttributes([.creationDate: data, .modificationDate: data], ofItemAtPath: parziale.path) } // date che il disco può non saper rappresentare
        try fm.createDirectory(at: cartella, withIntermediateDirectories: true)
        let n = nome as NSString
        for k in 1... {
            let file = cartella.appendingPathComponent(k == 1 ? nome : n.deletingPathExtension + " (\(k))" + (n.pathExtension.isEmpty ? "" : "." + n.pathExtension))
            if try Self.sposta(parziale, file) {
                segna { $0.salvati += 1 }
                if data == nil { senzaData += 1 }
                importati.aggiungi(chiave, file.path)
                return
            }
            if try uguali(parziale, file) { importati.aggiungi(chiave, file.path); return } // già importata, o copia dentro un album
        }
    }

    /// Falso se il nome è già preso.
    private static func sposta(_ da: URL, _ a: URL) throws -> Bool {
        if renamex_np(da.path, a.path, UInt32(RENAME_EXCL)) == 0 { return true }
        if errno == EEXIST { return false }
        guard errno == ENOTSUP || errno == EINVAL else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        if FileManager.default.fileExists(atPath: a.path) { return false } // dischi senza lo spostamento esclusivo
        try FileManager.default.moveItem(at: da, to: a)
        return true
    }

    /// Due JPEG sono uguali se lo è l'immagine: i dati aggiunti da questo programma non contano.
    private func uguali(_ uno: URL, _ due: URL) throws -> Bool {
        var cartella: ObjCBool = false
        if FileManager.default.fileExists(atPath: due.path, isDirectory: &cartella), cartella.boolValue { return false }
        let x = try FileLetto(uno.path), y = try FileLetto(due.path)
        var i: UInt64 = 0, j: UInt64 = 0
        if Metadati.jpeg(due.path), let a = Metadati.inizioImmagine(x), let b = Metadati.inizioImmagine(y) { (i, j) = (a, b) }
        guard x.lungo - i == y.lungo - j else { return false }
        while i < x.lungo {
            if annullato { throw CancellationError() }
            let a = try x.leggi(i, 1 << 20), b = try y.leggi(j, 1 << 20)
            if a != b || a.isEmpty { return false }
            i += UInt64(a.count)
            j += UInt64(b.count)
        }
        return true
    }

    /// I nomi arrivano da fuori: niente percorsi, né caratteri che Windows o un disco esterno rifiutano.
    static func pulisci(_ nome: String) -> String {
        var p = String(String.UnicodeScalarView(nome.unicodeScalars.map { $0.value < 32 || "<>:\"/\\|?*".unicodeScalars.contains($0) ? "_" : $0 }))
        while let u = p.last, u == "." || u == " " { p.removeLast() }
        if p.isEmpty || p.hasPrefix(".") || p.lowercased().corrisponde(#"^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\.|$)"#) { p = "_" + p }
        let tipo = (p as NSString).pathExtension
        guard p.utf8.count > 200 else { return p } // il limite del disco è 255 byte, e va lasciato posto a " (2)"
        let coda = tipo.utf8.count > 20 ? "" : "." + tipo
        p = String(p.dropLast(coda.count))
        while p.utf8.count + coda.utf8.count > 200 { p.removeLast() }
        return p + coda
    }
}

/// Foto già importate, riconosciute dalla chiave di chi le importa: una seconda importazione non deve rileggerle.
/// Vale solo se il file è ancora al suo posto e non è cambiato.
private final class Importati {
    private static let percorso = Dati.cartella.appendingPathComponent("importati.txt")
    private static let blocco = NSLock() // più account possono importare insieme

    private var note: [String: [(file: String, firma: String)]] = [:]
    private var nuove: [String] = []

    init() {
        Self.blocco.lock(); defer { Self.blocco.unlock() }
        for riga in ((try? String(contentsOf: Self.percorso, encoding: .utf8)) ?? "").split(separator: "\n") {
            let r = riga.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            if r.count == 3 { note[r[0], default: []].append((r[1], r[2])) }
        }
    }

    func trova(_ chiave: String, _ destinazione: URL) -> [String] {
        (note[chiave] ?? []).filter { $0.file.lowercased().hasPrefix(destinazione.path.lowercased() + "/") && Self.firma($0.file) == $0.firma }.map(\.file)
    }

    private static func firma(_ file: String) -> String? {
        var s = stat()
        return stat(file, &s) == 0 ? "\(s.st_size) \(s.st_mtimespec.tv_sec)" : nil
    }

    func aggiungi(_ chiave: String, _ file: String) {
        guard let firma = Self.firma(file), !(chiave + file).corrisponde(#"[\t\n]"#) else { return }
        note[chiave, default: []].append((file, firma))
        nuove.append("\(chiave)\t\(file)\t\(firma)\n")
        if nuove.count >= 200 { scrivi() }
    }

    func scrivi() { // serve solo a fare prima: se non riesce, pazienza
        Self.blocco.lock(); defer { Self.blocco.unlock() }
        defer { nuove = [] }
        if !FileManager.default.fileExists(atPath: Self.percorso.path) { FileManager.default.createFile(atPath: Self.percorso.path, contents: nil, attributes: [.posixPermissions: 0o600]) }
        guard !nuove.isEmpty, let f = try? FileHandle(forWritingTo: Self.percorso) else { return }
        _ = try? f.seekToEnd()
        try? f.write(contentsOf: Data(nuove.joined().utf8))
        try? f.close()
    }
}
