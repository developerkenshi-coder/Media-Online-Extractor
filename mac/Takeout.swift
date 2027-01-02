import Foundation

/// Foto e video di un'esportazione di Google Takeout, ordinati in Anno/Mese. Legge gli zip senza aprirli e le cartelle
/// "Takeout" che Safari lascia quando gli zip li apre lui. Date e nomi originali stanno in file JSON accanto alle foto,
/// a volte in un'altra parte della stessa esportazione.
final class Takeout: Importatore {
    private static let accessori = tipi("json html")
    // la cartella delle foto ha il nome nella lingua dell'account: si riconosce dai JSON accanto alle foto, in ogni lingua
    private static let rxJsonFoto = Rx(#"\.(jpe?g|heic|heif|png|gif|webp|mp4|mov|dng)(\.[a-z-]*)?(\(\d+\))?\.json$"#)
    // senza nemmeno un JSON resta il nome, nelle lingue più comuni
    private static let rxCartellaFoto = Rx("photo|foto|фото|zdj|写真|照片|相片|フォト|포토|사진")
    private static let rxAnno = Rx(#"(?<!\d)((?:18|19|20)\d\d)(?!\d)"#)
    private static let rxNumerato = Rx(#"^(.+)(\(\d+\))(\.[^.]*)?$"#)
    private static let rxModificata = Rx(#"^(.+)-[^-]+?(\(\d+\))?(\.[^.]+)$"#) // IMG-modificato.jpg, in ogni lingua
    private static let rxParte = Rx(#"^(takeout-.+)-(\d{3})(?: ?\(\d+\))?\.zip$"#)
    private static let rxCartella = Rx(#"^takeout( \d+)?$"#)

    private struct Media {
        var voce: Voce, cartella: String, nome: String, tipo: String
        var aggiunta = "" // estensione vera di un file che Google lascia senza
        var json: Voce?
        var nomeOriginale = false // il JSON è proprio il suo, quindi vale anche il titolo
    }

    private let fonti: [URL]
    private var daTenere: Set<Int> = []
    private var media: [Media] = []
    private var json: [String: Voce] = [:]
    private var altriServizi = false, sconosciuti = false, partiMancanti = false

    init(_ file: [String]) { fonti = file.map { URL(fileURLWithPath: $0) } }

    // MARK: ricerca

    static var cartellaDownload: URL {
        #if PROVA
        if let finta = ambiente["FINTO_DOWNLOAD"] { return URL(fileURLWithPath: finta) }
        #endif
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    /// La cartella "Takeout", o quella che la contiene; nil se non è un'esportazione: non si tocca nessun'altra cartella.
    static func radice(_ c: URL) -> URL? {
        if rxCartella.trova(c.lastPathComponent) { return c }
        let dentro = c.appendingPathComponent("Takeout")
        return cartella(dentro) ? dentro : nil
    }

    static func cartella(_ u: URL) -> Bool { (try? u.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }

    /// Esportazioni finite di scaricare nella cartella Download. Un download in corso ha un altro nome o un segnaposto vuoto.
    static func cerca() -> [String] {
        let tutti = (try? FileManager.default.contentsOfDirectory(at: cartellaDownload, includingPropertiesForKeys: [.fileSizeKey, .isDirectoryKey])) ?? []
        return tutti.filter {
            let n = $0.lastPathComponent.lowercased()
            guard n.hasPrefix("takeout") else { return false }
            return cartella($0) ? radice($0) != nil : n.hasPrefix("takeout-") && n.hasSuffix(".zip") && ((try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) > 0
        }.map(\.path).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Le parti arrivano una alla volta: prima di importare da soli si aspetta che non ne arrivino più.
    static func ferme(_ file: [String]) -> Bool {
        var attesa = 600.0
        #if PROVA
        attesa = Double(ambiente["FINTO_ATTESA"] ?? "") ?? attesa
        #endif
        guard let tutti = try? FileManager.default.contentsOfDirectory(atPath: cartellaDownload.path),
              !tutti.contains(where: { tipi("crdownload part partial download").contains(tipo($0)) }) else { return false }
        return file.allSatisfy {
            // una cartella aperta da uno zip ha le date di allora: conta quando è arrivata qui
            guard let v = try? URL(fileURLWithPath: $0).resourceValues(forKeys: [.contentModificationDateKey, .addedToDirectoryDateKey]) else { return false }
            return [v.contentModificationDate, v.addedToDirectoryDate].allSatisfy { Date().timeIntervalSince($0 ?? .distantPast) > attesa }
        }
    }

    // MARK: lettura

    private func apri() throws {
        media = []; json = [:]; daTenere = []; altriServizi = false; sconosciuti = false
        var voci: [(Int, Voce)] = []
        for (i, f) in fonti.enumerated() {
            let nome = f.lastPathComponent
            guard FileManager.default.fileExists(atPath: f.path) else { throw Guasto(T("Non trovo più il file ") + nome + ".") }
            do { voci += try (Self.cartella(f) ? dentro(f) : ArchivioZip.voci(f.path)).map { (i, $0) } }
            catch let e as Guasto { throw e }
            catch is CocoaError { throw Guasto(T("Il file ") + nome + T(" è incompleto o danneggiato. Scaricalo di nuovo.")) }
            catch { throw Guasto(T("Non riesco ad aprire il file ") + nome + T(". Controlla che il download sia finito.")) }
        }
        let divise = voci.map { $0.1.nome.split(omittingEmptySubsequences: false) { $0 == "/" || $0 == "\\" }.map(String.init) }
        let foto = Set(divise.filter { $0.count > 3 && Self.rxJsonFoto.trova($0.last!) }.map { $0[1] })
        for ((i, v), parti) in zip(voci, divise) { classifica(v, i, parti, foto) }
        for i in media.indices { trovaJson(&media[i]) }
        byte = media.reduce(0) { $0 + $1.voce.lungo }
        let quanti = media.count, video = media.filter { Self.tipiVideo.contains($0.tipo) }.count
        segna { $0.totale = quanti; $0.video = video }
        cercaPartiMancanti()
    }

    /// I file di un'esportazione già aperta, con il percorso che avrebbero nello zip.
    private func dentro(_ cartella: URL) throws -> [Voce] {
        guard let base = Self.radice(cartella)?.resolvingSymlinksInPath() else { throw Guasto(T("Scegli i file .zip o le cartelle \"Takeout\" dell'esportazione.")) }
        let chiavi: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        var guasto: Error?
        guard let e = FileManager.default.enumerator(at: base, includingPropertiesForKeys: Array(chiavi), options: .skipsHiddenFiles, errorHandler: { guasto = $1; return false }) else { throw POSIXError(.EACCES) }
        var voci: [Voce] = []
        for case let u as URL in e {
            let v = try u.resourceValues(forKeys: chiavi)
            guard v.isRegularFile == true else { continue }
            let relativo = String(u.resolvingSymlinksInPath().path.dropFirst(base.path.count)).precomposedStringWithCanonicalMapping
            voci.append(Voce(nome: "Takeout" + relativo, lungo: Int64(v.fileSize ?? 0),
                             impronta: "c\(Int(v.contentModificationDate?.timeIntervalSince1970 ?? 0))", dove: .cartella(u)))
        }
        if let guasto { throw guasto }
        return voci
    }

    private func classifica(_ v: Voce, _ i: Int, _ parti: [String], _ cartelleFoto: Set<String>) {
        let nome = parti.last!
        if nome.isEmpty { return } // cartella
        let tipo = Self.tipo(Self.pulisci(nome))
        if parti.count < 3 { // indice dell'esportazione, accanto alle cartelle dei servizi
            if !Self.accessori.contains(tipo) { altriServizi = true; daTenere.insert(i) }
            return
        }
        guard cartelleFoto.contains(parti[1]) || Self.rxCartellaFoto.trova(parti[1]) else { altriServizi = true; daTenere.insert(i); return }
        let cartella = parti.dropLast().joined(separator: "/")
        let noto = Self.tipiFoto.contains(tipo) || Self.tipiVideo.contains(tipo)
        if !Self.accessori.contains(tipo), !noto || tipo == "mp", let vero = Self.riconosci(v) {
            media.append(Media(voce: v, cartella: cartella, nome: nome, tipo: vero, aggiunta: "." + vero))
        } else if noto { media.append(Media(voce: v, cartella: cartella, nome: nome, tipo: tipo)) }
        else if !Self.accessori.contains(tipo) { sconosciuti = true; daTenere.insert(i); errore(T("Tipo di file non riconosciuto: ") + v.nome) }
        else {
            let k = (cartella + "/" + nome).lowercased()
            if json[k] == nil { json[k] = v }
        }
    }

    /// I video delle foto in movimento arrivano come .MP, .MP.COVER o senza estensione: si guarda il contenuto.
    private static func riconosci(_ v: Voce) -> String? {
        var b: [UInt8] = []
        try? v.leggi { b += $0.prefix(12); return b.count < 12 }
        guard b.count >= 12 else { return nil }
        if b.starts(with: [0xFF, 0xD8, 0xFF]) { return "jpg" }
        let blocco = String(decoding: b[4..<8], as: UTF8.self), marca = String(decoding: b[8..<12], as: UTF8.self)
        if ["wide", "mdat", "moov"].contains(blocco) { return "mov" } // QuickTime può non avere ftyp
        guard blocco == "ftyp" else { return nil }
        return marca == "qt  " ? "mov" : marca.hasPrefix("hei") || marca == "mif1" ? "heic" : "mp4"
    }

    private func cercaPartiMancanti() {
        var numeri: [String: Set<Int>] = [:]
        for f in fonti { if let g = Self.rxParte.gruppi(f.lastPathComponent), let n = Int(g[2]) { numeri[g[1].lowercased(), default: []].insert(n) } }
        let mancanti = numeri.sorted { $0.key < $1.key }.flatMap { g in (1...max(1, g.value.max()!)).filter { !g.value.contains($0) } }.map { String(format: "%03d", $0) }
        partiMancanti = !mancanti.isEmpty
        var motivi = [partiMancanti
            ? T("Mancano delle parti dell'esportazione (") + mancanti.prefix(5).joined(separator: ", ") + T("). Scaricale e scegli di nuovo i file, oppure continua: quelli dell'esportazione saranno conservati.")
            : T("Alla fine restano solo foto e video: i file importati dell'esportazione vanno nel Cestino.")]
        if fonti.contains(where: Self.cartella) { motivi.append(T("Una cartella già aperta non dice di quante parti è fatta l'esportazione: controlla di averle scaricate tutte.")) }
        if altriServizi { motivi.append(T("Restano quelli che contengono anche dati di altri servizi Google.")) }
        if sconosciuti { motivi.append(T("Restano quelli con file che non riconosco come foto o video.")) }
        avvertenza = motivi.joined(separator: " ")
    }

    // MARK: JSON

    private func trovaJson(_ m: inout Media) {
        m.json = cercaJson(m.cartella, m.nome)
        m.nomeOriginale = m.json != nil
        if m.json != nil { return }
        // la copia modificata non ha un JSON suo: usa quello dell'originale
        if let x = Self.rxModificata.gruppi(m.nome) { m.json = cercaJson(m.cartella, x[1] + x[2] + x[3]) }
        // il video di una Live Photo o di una foto in movimento usa quello della foto
        guard m.json == nil, Self.tipiVideo.contains(m.tipo) else { return }
        let base = (Self.pulisci(m.nome) as NSString).deletingPathExtension
        for t in [".HEIC", ".JPG", ".JPEG", ".HEIF", ".PNG"] {
            m.json = cercaJson(m.cartella, m.nome + t) ?? cercaJson(m.cartella, base + t)
            if m.json != nil { return }
        }
    }

    private func cercaJson(_ cartella: String, _ nome: String) -> Voce? {
        let c = cartella.lowercased() + "/"
        // Google sposta il numero dei doppioni: IMG(1).jpg ha IMG.jpg.supplemental-metadata(1).json
        if let g = Self.rxNumerato.gruppi(nome), let v = tronchi(c, g[1] + g[3], 46 - g[2].utf16.count, g[2]) { return v }
        return tronchi(c, nome, 46, "")
    }

    /// Google tronca il nome del JSON a 46 caratteri, senza contare ".json".
    private func tronchi(_ cartella: String, _ nome: String, _ minimo: Int, _ coda: String) -> Voce? {
        let pieno = Array((nome + ".supplemental-metadata").lowercased().utf16)
        for l in stride(from: pieno.count, through: max(0, min(nome.utf16.count, minimo)), by: -1) {
            if let v = json[cartella + String(decoding: pieno[..<l], as: UTF16.self) + coda + ".json"] { return v }
        }
        return nil
    }

    private static func leggiJson(_ m: Media) -> (dati: Metadati.Aggiunte, titolo: String?) {
        var r = Metadati.Aggiunte(), testo = Data()
        guard let j = m.json, j.lungo <= 1 << 20 else { return (r, nil) } // quelli di Google sono di pochi KB
        try? j.leggi { testo.append(contentsOf: $0); return true }
        guard let d = try? JSONSerialization.jsonObject(with: testo) as? [String: Any] else { return (r, nil) }
        r.descrizione = d["description"] as? String
        if let g = d["geoData"] as? [String: Any], let lat = g["latitude"] as? Double, let lon = g["longitude"] as? Double,
           lat != 0 || lon != 0, abs(lat) <= 90, abs(lon) <= 180 { // zero e zero vuol dire "posizione sconosciuta"
            r.latitudine = lat
            r.longitudine = lon
            r.altitudine = g["altitude"] as? Double
        }
        // dal 1800 al 9999
        if let s = (d["photoTakenTime"] as? [String: Any])?["timestamp"] as? String, let n = Int64(s), (-5_364_662_400...253_402_300_799).contains(n) { r.scatto = Date(timeIntervalSince1970: Double(n)) }
        return (r, d["title"] as? String)
    }

    // MARK: importazione

    override func conta() throws { try apri() }

    override func importa(_ destinazione: URL, completa: Bool) throws {
        try apri()
        // prima le foto con la data: le copie senza JSON (album) si riconoscono da quelle già salvate
        try importa(media.filter { $0.json != nil } + media.filter { $0.json == nil }, nome: { $0.voce.nome }, destinazione: destinazione) { try salva($0, destinazione, completa) }
    }

    private func salva(_ m: Media, _ destinazione: URL, _ completa: Bool) throws {
        var (dati, titolo) = Self.leggiJson(m)
        var nome = Self.pulisci(m.nome)
        if m.nomeOriginale, let t = titolo.map(Self.pulisci), Self.tipo(t) == Self.tipo(nome) { nome = t }
        nome += m.aggiunta
        let mostrato = nome
        segna { $0.file = mostrato }

        let chiave = "\(m.voce.impronta)|\(m.voce.lungo)|\(m.nome)"
        // senza JSON basta che la stessa foto sia già nella destinazione, in qualunque mese
        if giaImportata(chiave, dati.scatto == nil ? nil : cartella(m, destinazione, dati.scatto), destinazione) { return }

        let parziale = nuovoParziale(destinazione), originale = dati.scatto
        defer { try? FileManager.default.removeItem(at: parziale) }
        // shortcut: un JPEG oltre 256 MB resta senza i dati aggiunti; se servirà, completarlo su disco
        if completa, Metadati.jpeg(nome), m.voce.lungo <= 1 << 28 {
            var foto = Data(capacity: Int(m.voce.lungo)) // in memoria: completata su disco, verrebbe scritta due volte
            try m.voce.leggi { foto.append(contentsOf: $0); if annullato { throw CancellationError() }; return true }
            dati.scatto = dati.scatto ?? Metadati.data(jpeg: foto)
            try Metadati.completa(foto, dati).write(to: parziale)
        } else {
            if case .cartella(let da) = m.voce.dove {
                try FileManager.default.copyItem(at: da, to: parziale) // sullo stesso disco è immediato e non occupa spazio
                removexattr(parziale.path, "com.apple.quarantine", 0)
                try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: parziale.path)
            } else {
                FileManager.default.createFile(atPath: parziale.path, contents: nil)
                let f = try FileHandle(forWritingTo: parziale)
                defer { try? f.close() }
                try m.voce.leggi { try f.write(contentsOf: $0); if annullato { throw CancellationError() }; return true }
            }
            dati.scatto = dati.scatto ?? Metadati.data(file: parziale, tipo: m.tipo)
        }
        let vecchia = originale == nil ? nil : senzaMese(chiave, destinazione)
        try deposita(parziale, nome: nome, data: dati.scatto, cartella: cartella(m, destinazione, dati.scatto), chiave: chiave)
        if let vecchia { try? FileManager.default.removeItem(atPath: vecchia) } // importata prima che arrivasse la parte con la sua data: ora è al posto giusto
    }

    private func cartella(_ m: Media, _ destinazione: URL, _ data: Date?) -> URL {
        if let data { return Self.cartellaMese(destinazione, data) }
        guard let anno = Self.rxAnno.gruppi((m.cartella as NSString).lastPathComponent) else { return destinazione.appendingPathComponent(T("Senza data")) }
        return destinazione.appendingPathComponent(anno[1]).appendingPathComponent(T("Senza mese"))
    }

    // MARK: file importati

    /// Sposta nel Cestino i file importati senza errori e restituisce la nota da mostrare.
    override func conclusione() -> String {
        var tolti = 0
        for (i, f) in fonti.enumerated() where !daTenere.contains(i) && !partiMancanti {
            // foto rimaste senza data: la parte con le date può mancare, e una cartella non lo dice
            if senzaData > 0, Self.cartella(f) { continue }
            if Self.cestina(f) { tolti += 1 }
        }
        var nota = tolti == fonti.count ? T("I file dell'esportazione sono nel Cestino: svuotalo per liberare spazio.")
            : (tolti > 0 ? T("File dell'esportazione nel Cestino: ") + N(tolti) + ". " : "") + T("File dell'esportazione conservati: ") + N(fonti.count - tolti) + "."
                + (partiMancanti ? T(" Mancano delle parti dell'esportazione.") : "") + (altriServizi ? T(" Contengono anche dati di altri servizi Google.") : "")
                + (sconosciuti ? T(" Contengono file che non riconosco come foto o video.") : "")
        if senzaData > 0 { nota += T(" Foto e video senza la data di Google: ") + N(senzaData) + T(", in \"Senza mese\" o \"Senza data\".") }
        return nota
    }

    private static func cestina(_ f: URL) -> Bool {
        #if PROVA
        return (try? FileManager.default.moveItem(at: f, to: URL(fileURLWithPath: ambiente["FINTO_CESTINO"]!).appendingPathComponent(f.lastPathComponent))) != nil
        #else
        return (try? FileManager.default.trashItem(at: f, resultingItemURL: nil)) != nil
        #endif
    }

    override var seMancano: String { T(" I file dell'esportazione sono stati conservati.") }
}
