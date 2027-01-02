import Foundation
import zlib

/// Errore con un messaggio per l'utente.
struct Guasto: LocalizedError {
    let errorDescription: String?
    init(_ testo: String) { errorDescription = testo }
}

/// File letto a blocchi da qualunque posizione.
final class FileLetto {
    private let fd: Int32
    let lungo: UInt64

    init(_ percorso: String) throws {
        fd = open(percorso, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        var s = stat()
        guard fstat(fd, &s) == 0, s.st_size >= 0 else { close(fd); throw POSIXError(.EIO) }
        lungo = UInt64(s.st_size)
    }

    deinit { close(fd) }

    /// Fino a `quanti` byte: di meno solo in fondo al file.
    func leggi(_ dove: UInt64, _ quanti: Int) throws -> [UInt8] {
        guard dove < lungo, quanti > 0 else { return [] }
        let n = Int(min(UInt64(quanti), lungo - dove))
        return try [UInt8](unsafeUninitializedCapacity: n) { b, fatti in
            while fatti < n {
                let k = pread(fd, b.baseAddress! + fatti, n - fatti, off_t(dove) + off_t(fatti))
                if k < 0 { if errno == EINTR { continue }; throw POSIXError(.init(rawValue: errno) ?? .EIO) }
                if k == 0 { break }
                fatti += k
            }
        }
    }

    func esatti(_ dove: UInt64, _ quanti: Int) throws -> [UInt8] {
        let b = try leggi(dove, quanti)
        guard b.count == quanti else { throw CocoaError(.fileReadCorruptFile) }
        return b
    }
}

extension Array where Element == UInt8 {
    /// Numero di `n` byte, dal meno significativo. Chi chiama ha già controllato i limiti.
    func intel(_ i: Int, _ n: Int) -> UInt64 { (0..<n).reduce(0) { $0 | UInt64(self[i + $1]) << (8 * UInt64($1)) } }
    /// Numero di `n` byte, dal più significativo.
    func grande(_ i: Int, _ n: Int) -> UInt64 { (0..<n).reduce(0) { $0 << 8 | UInt64(self[i + $1]) } }
}

/// Un file dell'esportazione: dentro uno zip, oppure in una cartella già aperta.
struct Voce {
    enum Dove {
        case zip(FileLetto, metodo: Int, compresso: UInt64, inizio: UInt64, crc: UInt32)
        case cartella(URL)
    }
    /// Percorso dentro l'esportazione.
    let nome: String
    let lungo: Int64
    /// Impronta del contenuto, per riconoscerlo a una seconda importazione senza rileggerlo.
    let impronta: String
    let dove: Dove

    /// Passa il contenuto a pezzi; chi lo riceve restituisce false per fermarsi prima. Alla fine lunghezza e impronta devono tornare.
    func leggi(_ usa: (UnsafeRawBufferPointer) throws -> Bool) throws {
        switch dove {
        case .cartella(let url):
            let f = try FileLetto(url.path)
            var fatti: UInt64 = 0
            while true {
                let b = try f.leggi(fatti, 1 << 20)
                if b.isEmpty { break }
                fatti += UInt64(b.count)
                if try !b.withUnsafeBytes(usa) { return }
            }
            guard fatti == UInt64(lungo) else { throw Guasto(T("il file è cambiato durante la lettura")) }
        case .zip(let f, let metodo, let compresso, let inizio, let crc):
            let danno = Guasto(T("il file nello zip è danneggiato"))
            let testa = try f.leggi(inizio, 30)
            guard testa.count == 30, testa.intel(0, 4) == 0x04034b50, metodo == 0 || metodo == 8 else { throw danno }
            var posto = inizio + 30 + testa.intel(26, 2) + testa.intel(28, 2)
            let fine = posto + compresso
            var conto: uLong = 0, scritti: Int64 = 0
            func consegna(_ b: UnsafeRawBufferPointer) throws -> Bool {
                scritti += Int64(b.count)
                // il conto dello spazio si fida della dimensione dichiarata: non si scrive un byte di più
                if scritti > lungo { throw Guasto(T("il file nello zip è più grande di quanto dichiara")) }
                conto = crc32(conto, b.bindMemory(to: UInt8.self).baseAddress, uInt(b.count))
                return try usa(b)
            }
            if metodo == 0 {
                while posto < fine {
                    let b = try f.leggi(posto, Int(min(1 << 20, fine - posto)))
                    if b.isEmpty { break }
                    posto += UInt64(b.count)
                    if try !b.withUnsafeBytes(consegna) { return }
                }
            } else {
                var z = z_stream()
                guard inflateInit2_(&z, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw danno }
                defer { inflateEnd(&z) }
                var uscita = [UInt8](repeating: 0, count: 1 << 18)
                var finito = false
                while !finito, posto < fine {
                    var b = try f.leggi(posto, Int(min(1 << 18, fine - posto)))
                    if b.isEmpty { break }
                    posto += UInt64(b.count)
                    let continua = try b.withUnsafeMutableBufferPointer { e -> Bool in
                        z.next_in = e.baseAddress
                        z.avail_in = uInt(e.count)
                        repeat {
                            let (esito, n) = uscita.withUnsafeMutableBufferPointer { u -> (Int32, Int) in
                                z.next_out = u.baseAddress
                                z.avail_out = uInt(u.count)
                                let r = inflate(&z, Z_NO_FLUSH)
                                return (r, u.count - Int(z.avail_out))
                            }
                            guard esito == Z_OK || esito == Z_STREAM_END || esito == Z_BUF_ERROR else { throw danno }
                            if n > 0, try !uscita.withUnsafeBytes({ try consegna(UnsafeRawBufferPointer(rebasing: $0[..<n])) }) { return false }
                            if esito == Z_STREAM_END { finito = true; break }
                            if esito == Z_BUF_ERROR { break } // serve altro ingresso
                        } while z.avail_in > 0 || z.avail_out == 0
                        return true
                    }
                    if !continua { return }
                }
            }
            guard scritti == lungo, UInt32(conto) == crc else { throw danno }
        }
    }
}

/// Indice di uno zip di Takeout, anche oltre i 4 GB.
enum ArchivioZip {
    static func voci(_ percorso: String) throws -> [Voce] {
        let rotto = CocoaError(.fileReadCorruptFile)
        let f = try FileLetto(percorso)
        // la fine dell'indice sta in fondo, prima di un commento di 64 KB al massimo
        let codaLunga = min(f.lungo, 22 + 65535)
        let coda = try f.esatti(f.lungo - codaLunga, Int(codaLunga))
        guard var i = Optional(coda.count - 22), i >= 0 else { throw rotto }
        while i >= 0, !(coda[i] == 0x50 && coda.intel(i, 4) == 0x06054b50) { i -= 1 }
        guard i >= 0 else { throw rotto }
        var quante = coda.intel(i + 10, 2), inizio = coda.intel(i + 16, 4)
        if i >= 20, coda.intel(i - 20, 4) == 0x07064b50 {
            let fine = try f.esatti(coda.intel(i - 12, 8), 56)
            guard fine.intel(0, 4) == 0x06064b50 else { throw rotto }
            quante = fine.intel(32, 8)
            inizio = fine.intel(48, 8)
        }
        let termine = f.lungo - codaLunga + UInt64(i)
        guard inizio <= termine, termine - inizio < 1 << 30 else { throw rotto }
        let b = try termine == inizio ? [] : f.esatti(inizio, Int(termine - inizio))
        var voci: [Voce] = [], p = 0
        for _ in 0..<quante {
            guard p + 46 <= b.count, b.intel(p, 4) == 0x02014b50 else { throw rotto }
            let n = Int(b.intel(p + 28, 2)), e = Int(b.intel(p + 30, 2)), c = Int(b.intel(p + 32, 2))
            guard p + 46 + n + e + c <= b.count else { throw rotto }
            var compresso = b.intel(p + 20, 4), lungo = b.intel(p + 24, 4), dove = b.intel(p + 42, 4)
            var x = p + 46 + n
            let fineExtra = x + e
            while x + 4 <= fineExtra {
                let l = Int(b.intel(x + 2, 2))
                if b.intel(x, 2) == 1 {
                    // zip64: in quest'ordine, e solo i valori che non stavano in 32 bit
                    var q = x + 4
                    let limite = min(fineExtra, q + l)
                    func grande(_ v: inout UInt64) throws {
                        guard v == 0xFFFF_FFFF else { return }
                        guard q + 8 <= limite else { throw rotto }
                        v = b.intel(q, 8)
                        q += 8
                    }
                    try grande(&lungo); try grande(&compresso); try grande(&dove)
                    break
                }
                x += 4 + l
            }
            guard lungo <= UInt64(Int64.max), compresso <= f.lungo, dove <= f.lungo else { throw rotto }
            let nome = b[(p + 46)..<(p + 46 + n)], crc = UInt32(b.intel(p + 16, 4))
            voci.append(Voce(nome: String(bytes: nome, encoding: .utf8) ?? String(bytes: nome, encoding: .windowsCP1252) ?? String(decoding: nome, as: UTF8.self),
                             lungo: Int64(lungo), impronta: String(format: "%08x", crc),
                             dove: .zip(f, metodo: Int(b.intel(p + 10, 2)), compresso: compresso, inizio: dove, crc: crc)))
            p += 46 + n + e + c
        }
        return voci
    }
}
