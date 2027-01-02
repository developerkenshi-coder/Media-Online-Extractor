import Foundation
import ImageIO

/// Data, posizione e descrizione dentro foto e video. Scrive solo nei JPEG e solo i dati che mancano:
/// l'immagine non viene ricompressa e i dati già presenti, compresi quelli del produttore, non si spostano.
enum Metadati {
    static func jpeg(_ nome: String) -> Bool { ["jpg", "jpeg", "jpe"].contains((nome as NSString).pathExtension.lowercased()) }

    static let calendario: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }()

    // MARK: lettura della data

    /// Data dello scatto scritta nel file; nil se non c'è.
    static func data(file: URL, tipo: String) -> Date? {
        if ["mp4", "mov", "m4v", "3gp", "3g2", "mp"].contains(tipo.lowercased()) { return (try? FileLetto(file.path)).flatMap { try? dataVideo($0) } }
        return CGImageSourceCreateWithURL(file as CFURL, nil).flatMap(scatto)
    }

    static func data(jpeg: Data) -> Date? { CGImageSourceCreateWithData(jpeg as CFData, nil).flatMap(scatto) }

    private static func scatto(_ s: CGImageSource) -> Date? {
        guard let p = CGImageSourceCopyPropertiesAtIndex(s, 0, [kCGImageSourceShouldCache: false] as CFDictionary) as? [CFString: Any],
              let exif = p[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let t = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        // l'EXIF non ha il fuso: è l'ora del posto, come quella di questo computer
        let n = t.split { !$0.isNumber }.compactMap { Int($0) }
        guard n.count >= 6, n[0] > 1800, (1...12).contains(n[1]), (1...31).contains(n[2]), n[3] < 24, n[4] < 60, n[5] < 61 else { return nil }
        return calendario.date(from: DateComponents(year: n[0], month: n[1], day: n[2], hour: n[3], minute: n[4], second: n[5]))
    }

    /// Scorre i blocchi del file fino a moov/mvhd, che contiene i secondi dal 1904.
    private static func dataVideo(_ f: FileLetto) throws -> Date? {
        var p: UInt64 = 0, fine = f.lungo
        while p + 8 <= fine {
            let t = try f.esatti(p, 8)
            var lungo = t.grande(0, 4), testa: UInt64 = 8
            if lungo == 1 { lungo = try f.esatti(p + 8, 8).grande(0, 8); testa = 16 } else if lungo == 0 { lungo = fine - p }
            guard lungo >= 8, lungo <= f.lungo else { return nil }
            switch String(decoding: t[4...], as: UTF8.self) {
            case "moov": fine = min(fine, p + lungo); p += testa // entra nel blocco
            case "mvhd":
                let v = try f.esatti(p + testa, 12)
                let secondi = v[0] == 1 ? v.grande(4, 8) : v.grande(4, 4)
                let d = Date(timeIntervalSince1970: Double(secondi) - 2_082_844_800)
                return secondi > 2_082_844_800 + 31_536_000 && d < .distantFuture ? d : nil // zero o data di fabbrica
            default: p += lungo
            }
        }
        return nil
    }

    // MARK: JPEG

    /// Posizione del primo byte dell'immagine vera (marcatore SOS), dopo tutti i metadati; nil se non è un JPEG.
    static func inizioImmagine(_ f: FileLetto) -> UInt64? { scorri { (try? f.leggi(UInt64($0), $1)) ?? [] }.map { UInt64($0.immagine) } }

    private static func scorri(_ leggi: (Int, Int) -> [UInt8]) -> (immagine: Int, exif: Range<Int>?)? {
        guard leggi(0, 2) == [0xFF, 0xD8] else { return nil }
        var p = 2, exif: Range<Int>?
        while true {
            let t = leggi(p, 10)
            guard t.count >= 4, t[0] == 0xFF else { return nil }
            if t[1] == 0xFF { p += 1; continue } // riempimento ammesso dal formato
            if t[1] == 0xDA { return (p, exif) }
            let lungo = Int(t.grande(2, 2))
            guard lungo >= 2 else { return nil }
            if t[1] == 0xE1, exif == nil, lungo >= 8, t.count == 10, Array(t[4...]) == firma { exif = p..<(p + 2 + lungo) }
            p += 2 + lungo
        }
    }

    private static let firma: [UInt8] = Array("Exif".utf8) + [0, 0]

    struct Aggiunte {
        var scatto: Date?, latitudine: Double?, longitudine: Double?, altitudine: Double?, descrizione: String?
    }

    /// Il JPEG con i dati che mancavano. Se non ne mancano o il file è anomalo, è quello ricevuto.
    static func completa(_ foto: Data, _ a: Aggiunte) -> Data {
        guard let s = scorri({ $0 < foto.count ? Array(foto[(foto.startIndex + $0)..<(foto.startIndex + min(foto.count, $0 + $1))]) : [] }) else { return foto }
        var vecchio: [UInt8] = Array("II".utf8) + [42, 0, 8, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        if let e = s.exif {
            guard e.upperBound <= foto.count else { return foto }
            vecchio = Array(foto[(foto.startIndex + e.lowerBound + 10)..<(foto.startIndex + e.upperBound)])
        }
        // EXIF rovinato, niente da aggiungere, o non ci sta in un segmento: la foto resta quella originale
        guard var t = Tiff(vecchio), let nuovo = try? t.completa(a), nuovo.count + 8 <= 65535 else { return foto }
        let l = nuovo.count + 8, taglio = s.exif ?? 2..<2
        var r = Data(capacity: foto.count + l + 2)
        r.append(foto.prefix(taglio.lowerBound))
        r.append(contentsOf: [0xFF, 0xE1, UInt8(l >> 8), UInt8(l & 255)] + firma + nuovo)
        r.append(foto.dropFirst(taglio.upperBound))
        return r
    }

    /// Blocco TIFF dell'EXIF. Le tabelle nuove si aggiungono in fondo e cambia solo il puntatore iniziale:
    /// tutte le posizioni già scritte nel blocco restano valide.
    private struct Tiff {
        struct Campo { var tag: Int, tipo: Int, quanti: Int, valore: [UInt8] }
        struct Rovinato: Error {}
        static let descrizione = 0x010E, exif = 0x8769, gps = 0x8825, scatto = 0x9003, digitale = 0x9004

        var b: [UInt8]
        let intel: Bool

        init?(_ dati: [UInt8]) {
            guard dati.count >= 8, [[0x49, 0x49, 42, 0], [0x4D, 0x4D, 0, 42]].contains(Array(dati[..<4])) else { return nil }
            b = dati
            intel = dati[0] == 0x49
        }

        func numero(_ i: Int, _ n: Int) throws -> Int {
            guard i >= 0, i + n <= b.count else { throw Rovinato() }
            return Int(intel ? b.intel(i, n) : b.grande(i, n))
        }

        func byte(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(truncatingIfNeeded: v >> (8 * (intel ? $0 : n - 1 - $0))) } }

        func tabella(_ i: Int) throws -> (campi: [Campo], seguente: Int) {
            let n = try numero(i, 2)
            let campi = try (0..<n).map { k -> Campo in
                let p = i + 2 + 12 * k
                _ = try numero(p + 8, 4) // controlla che il campo sia dentro il blocco
                return try Campo(tag: numero(p, 2), tipo: numero(p + 2, 2), quanti: numero(p + 4, 4), valore: Array(b[(p + 8)..<(p + 12)]))
            }
            return (campi, (try? numero(i + 2 + 12 * n, 4)) ?? 0)
        }

        func sotto(_ radice: [Campo], _ tag: Int) throws -> [Campo] {
            guard let v = radice.first(where: { $0.tag == tag }) else { return [] }
            return try tabella(Int(intel ? v.valore.intel(0, 4) : v.valore.grande(0, 4))).campi
        }

        mutating func aggiungi(_ dati: [UInt8]) -> Int {
            if b.count % 2 != 0 { b.append(0) }
            defer { b += dati }
            return b.count
        }

        mutating func nuovo(_ tag: Int, _ tipo: Int, _ quanti: Int, _ dati: [UInt8]) -> Campo {
            Campo(tag: tag, tipo: tipo, quanti: quanti, valore: dati.count <= 4 ? dati + [UInt8](repeating: 0, count: 4 - dati.count) : byte(aggiungi(dati), 4))
        }

        mutating func testo(_ tag: Int, _ s: String) -> Campo { let d = Array(s.utf8) + [0]; return nuovo(tag, 2, d.count, d) }

        mutating func frazioni(_ tag: Int, _ valori: [Double]) -> Campo {
            nuovo(tag, 5, valori.count, valori.flatMap { byte(Int(($0 * 10000).rounded()), 4) + byte(10000, 4) })
        }

        static func gradi(_ v: Double) -> [Double] {
            let v = abs(v), g = v.rounded(.down), m = ((v - g) * 60).rounded(.down)
            return [g, m, (v - g - m / 60) * 3600]
        }

        mutating func scrivi(_ campi: [Campo], _ seguente: Int) -> Int {
            var b = byte(campi.count, 2)
            for c in campi.sorted(by: { $0.tag < $1.tag }) { b += byte(c.tag, 2); b += byte(c.tipo, 2); b += byte(c.quanti, 4); b += c.valore }
            b += byte(seguente, 4)
            return aggiungi(b)
        }

        mutating func cambia(_ radice: inout [Campo], _ tag: Int, _ sotto: [Campo]) {
            radice.removeAll { $0.tag == tag }
            radice.append(Campo(tag: tag, tipo: 4, quanti: 1, valore: byte(scrivi(sotto, 0), 4)))
        }

        /// Nil se non manca nulla.
        mutating func completa(_ a: Aggiunte) throws -> [UInt8]? {
            var (radice, seguente) = try tabella(numero(4, 4))
            var exif = try sotto(radice, Self.exif), gps = try sotto(radice, Self.gps)
            var cambiato = false
            if let d = a.scatto, !exif.contains(where: { $0.tag == Self.scatto }) {
                let c = calendario.dateComponents([.year, .month, .day, .hour, .minute, .second], from: d)
                let s = String(format: "%04d:%02d:%02d %02d:%02d:%02d", c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!)
                exif.removeAll { $0.tag == Self.digitale }
                exif.append(testo(Self.scatto, s))
                exif.append(testo(Self.digitale, s))
                cambia(&radice, Self.exif, exif)
                cambiato = true
            }
            if let lat = a.latitudine, let lon = a.longitudine, !gps.contains(where: { $0.tag == 2 }) {
                gps.removeAll { $0.tag <= 6 }
                gps.append(nuovo(0, 1, 4, [2, 3, 0, 0]))
                gps.append(testo(1, lat < 0 ? "S" : "N"))
                gps.append(frazioni(2, Self.gradi(lat)))
                gps.append(testo(3, lon < 0 ? "W" : "E"))
                gps.append(frazioni(4, Self.gradi(lon)))
                if let alt = a.altitudine, alt != 0, abs(alt) < 400_000 {
                    gps.append(nuovo(5, 1, 1, [alt < 0 ? 1 : 0]))
                    gps.append(frazioni(6, [abs(alt)]))
                }
                cambia(&radice, Self.gps, gps)
                cambiato = true
            }
            if let d = a.descrizione?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty, !radice.contains(where: { $0.tag == Self.descrizione }) {
                radice.append(testo(Self.descrizione, d))
                cambiato = true
            }
            guard cambiato else { return nil }
            b.replaceSubrange(4..<8, with: byte(scrivi(radice, seguente), 4))
            return b
        }
    }
}
