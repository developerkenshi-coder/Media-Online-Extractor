import Foundation
import ImageCaptureCore

/// Un telefono collegato con il cavo.
struct Dispositivo: Equatable, Identifiable {
    let id: String, nome: String
    /// Falso se è bloccato o se non ha ancora autorizzato questo Mac.
    var leggibile: Bool
    var apple: Bool
}

struct FileTelefono {
    let percorso: String, nome: String
    let peso: Int64
    let data: Date?
    let origine: AnyObject?
}

/// Foto e video di un telefono Android o di un iPhone collegato con il cavo, copiati così come sono.
/// Il telefono viene solo letto: qui non c'è nulla che possa cancellare o modificare.
final class Telefono: Importatore {
    // migliaia di vocali e adesivi accanto alle foto, e i dati privati delle app
    private static let rxInutili = Rx(#"(^|/)(\.[^/]*|Databases|Backups|Music|Ringtones|Notifications|Alarms|Podcasts|Android/(data|obb)|(WhatsApp|WhatsApp Business|Telegram) (?!(Business|(Business )?(Images|Video))(/|$))[^/]+)(/|$)"#)
    // le foto di queste app vanno in una cartella con il loro nome
    private static let rxApp = Rx("(?:^|/)(WhatsApp Business|WhatsApp|Telegram|Signal|Messenger|Instagram|Facebook|Snapchat|Viber)(?: Images| Video)?/|(?:^|/)Android/media/.*?/([^/]+) (?:Images|Video)/")

    private let dispositivo: Dispositivo
    private var media: [FileTelefono] = []

    init(_ d: Dispositivo) { dispositivo = d }

    static func scollegato() -> Interrotta { Interrotta(T("Il telefono non è più raggiungibile. Ricollegalo e sbloccalo, poi riprova.")) }

    override func conta() throws {
        media = try Telefoni.qui.elenco(dispositivo.id, annullato: { self.annullato }).filter {
            let t = Self.tipo(Self.pulisci($0.nome))
            return (Self.tipiFoto.contains(t) || Self.tipiVideo.contains(t)) && !Self.rxInutili.trova($0.percorso)
        }
        let quanti = media.count, video = media.filter { Self.tipiVideo.contains(Self.tipo(Self.pulisci($0.nome))) }.count
        segna { $0.totale = quanti; $0.video = video }
        byte = media.reduce(0) { $0 + $1.peso }
        avvertenza = T("Tieni il telefono collegato e sbloccato fino alla fine. Viene solo letto: non cancello e non cambio nulla.") + " " + (dispositivo.apple
            ? T("Con \"Ottimizza spazio\" gli originali stanno su iCloud e qui possono mancare: per quelli aggiungi l'account iCloud.")
            : T("Le foto tolte con \"Libera spazio\" di Google Foto non sono più sul telefono."))
    }

    override func importa(_ destinazione: URL, completa: Bool) throws {
        defer { Telefoni.qui.lascia(dispositivo.id) }
        if media.isEmpty || !Telefoni.qui.vivo(dispositivo.id) { try conta() } // finché il collegamento è lo stesso, l'elenco appena letto vale ancora
        try importa(media, nome: \.percorso, destinazione: destinazione) { try salva($0, destinazione) }
    }

    private func salva(_ f: FileTelefono, _ destinazione: URL) throws {
        let nome = Self.pulisci(f.nome)
        segna { $0.file = nome }
        let chiave = "tel|\(f.percorso)|\(f.peso)|\(Int(f.data?.timeIntervalSince1970 ?? 0))"
        if giaImportata(chiave, nil, destinazione) { return }
        let parziale = nuovoParziale(destinazione)
        defer { try? FileManager.default.removeItem(at: parziale) }
        do { try Telefoni.qui.copia(f, parziale, annullato: { self.annullato }) }
        catch let e as CancellationError { throw e }
        catch { if !Self.discoPieno(error), !Telefoni.qui.vivo(dispositivo.id) { throw Self.scollegato() }; throw error }
        let ricevuti = Int64((try parziale.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0)
        // oltre i 4 GB alcuni telefoni non dicono la dimensione
        if ricevuti == 0 || (f.peso != Int64(UInt32.max) && ricevuti < f.peso) { throw Guasto(T("il telefono ha inviato un file incompleto o convertito")) }
        let data = Metadati.data(file: parziale, tipo: Self.tipo(nome)) ?? f.data
        let dove = Self.cartellaApp(f.percorso).reduce(destinazione) { $0.appendingPathComponent($1) }
        try deposita(parziale, nome: nome, data: data, cartella: data.map { Self.cartellaMese(dove, $0) } ?? dove.appendingPathComponent(T("Senza data")), chiave: chiave)
    }

    /// WhatsApp tiene a parte le foto inviate, in "Sent"; le altre app non dicono quali lo sono.
    private static func cartellaApp(_ percorso: String) -> [String] {
        guard let a = rxApp.gruppi(percorso) else { return [] }
        let app = pulisci(a[1].isEmpty ? a[2] : a[1])
        if percorso.lowercased().contains("/sent/") { return [app, T("Mandate")] }
        return app.lowercased().hasPrefix("whatsapp") ? [app, T("Ricevute")] : [app]
    }

    override var seMancano: String { dispositivo.apple ? T(" Su iPhone scegli \"Mantieni originali\" nelle impostazioni di Foto, in fondo.") : "" }

    override func conclusione() -> String {
        T("Puoi scollegare il telefono: lì non è cambiato nulla.") + (senzaData > 0 ? T(" Foto e video senza data: ") + N(senzaData) + T(", in \"Senza data\".") : "")
    }
}

// MARK: accesso al telefono

protocol Telefoni_: AnyObject {
    /// I telefoni collegati, dal thread principale. Prova ad aprire quelli ancora chiusi.
    func cerca() -> [Dispositivo]
    /// Chiude quelli aperti che nessuno usa.
    func riposa(tranne inUso: Set<String>)
    func elenco(_ id: String, annullato: () -> Bool) throws -> [FileTelefono]
    func copia(_ f: FileTelefono, _ a: URL, annullato: () -> Bool) throws
    func vivo(_ id: String) -> Bool
    func lascia(_ id: String)
}

enum Telefoni {
    static let qui: Telefoni_ = {
        #if PROVA
        if let c = ambiente["FINTO_TELEFONO"] { return TelefoniFinti(URL(fileURLWithPath: c)) }
        #endif
        return Fotocamere()
    }()
}

/// La stessa via di Acquisizione Immagine: iPhone e, in modalità "Trasferimento foto", Android.
/// Lo stato si tocca solo dal thread principale, dove arrivano anche gli eventi.
private final class Fotocamere: NSObject, Telefoni_, ICDeviceBrowserDelegate, ICCameraDeviceDelegate {
    private let browser = ICDeviceBrowser()
    private var collegati: [ICCameraDevice] = []
    private var inApertura: Set<ObjectIdentifier> = [], completi: Set<ObjectIdentifier> = []

    private static func id(_ d: ICDevice) -> String { d.serialNumberString ?? d.persistentIDString ?? d.uuidString ?? "\(d.usbLocationID)" }
    private func trova(_ id: String) -> ICCameraDevice? { collegati.first { Self.id($0) == id } }

    func cerca() -> [Dispositivo] {
        if !browser.isBrowsing {
            browser.delegate = self
            browser.browsedDeviceTypeMask = ICDeviceTypeMask(rawValue: ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue)!
            browser.start()
        }
        collegati.forEach(apri)
        return collegati.map { Dispositivo(id: Self.id($0), nome: $0.name ?? T("Telefono"), leggibile: $0.hasOpenSession && !$0.isAccessRestrictedAppleDevice, apple: $0.usbVendorID == 0x05AC) }
    }

    private func apri(_ d: ICCameraDevice) {
        guard !d.hasOpenSession, inApertura.insert(ObjectIdentifier(d)).inserted else { return }
        d.mediaPresentation = .originalAssets // HEIC e HEVC così come sono
        d.requestOpenSession()
    }

    func riposa(tranne inUso: Set<String>) {
        for d in collegati where d.hasOpenSession && !inUso.contains(Self.id(d)) { d.requestCloseSession() }
    }

    func vivo(_ id: String) -> Bool { DispatchQueue.main.sync { trova(id).map { $0.hasOpenSession && completi.contains(ObjectIdentifier($0)) } ?? false } }
    func lascia(_ id: String) { DispatchQueue.main.async { self.trova(id)?.requestCloseSession() } }

    func elenco(_ id: String, annullato: () -> Bool) throws -> [FileTelefono] {
        while true {
            if annullato() { throw CancellationError() }
            let letti: [FileTelefono]? = try DispatchQueue.main.sync {
                guard let d = trova(id), !d.isAccessRestrictedAppleDevice else { throw Telefono.scollegato() }
                apri(d)
                return completi.contains(ObjectIdentifier(d)) ? file(d) : nil
            }
            if let letti { return letti }
            usleep(200_000)
        }
    }

    private func file(_ d: ICCameraDevice) -> [FileTelefono] {
        var visti = Set<ObjectIdentifier>(), trovati: [FileTelefono] = []
        func visita(_ v: ICCameraItem, _ dove: String) {
            guard visti.insert(ObjectIdentifier(v)).inserted else { return }
            let nome = v.name ?? ""
            if let c = v as? ICCameraFolder { c.contents?.forEach { visita($0, dove + nome + "/") }; return }
            guard let f = v as? ICCameraFile else { return }
            trovati.append(FileTelefono(percorso: dove + nome, nome: nome, peso: Int64(f.fileSize), data: f.exifCreationDate ?? f.fileCreationDate ?? f.creationDate ?? f.modificationDate, origine: f))
            // il video di una Live Photo e il RAW di una coppia possono stare solo accanto alla foto
            f.sidecarFiles?.forEach { visita($0, dove) }
            f.pairedRawImage.map { visita($0, dove) }
        }
        d.contents?.forEach { visita($0, "") }
        for v in d.mediaFiles ?? [] {
            var dove = "", c = v.parentFolder
            while let x = c { dove = (x.name ?? "") + "/" + dove; c = x.parentFolder }
            visita(v, dove)
        }
        return trovati
    }

    func copia(_ f: FileTelefono, _ a: URL, annullato: () -> Bool) throws {
        final class Esito: @unchecked Sendable { var nome: String?, errore: Error?; let pronto = DispatchSemaphore(value: 0) }
        let file = f.origine as! ICCameraFile, esito = Esito()
        let lavoro = DispatchQueue.main.sync {
            file.requestDownload(options: [.downloadsDirectoryURL: a.deletingLastPathComponent(), .saveAsFilename: a.lastPathComponent, .overwrite: true, .sidecarFiles: false]) { nome, errore in
                esito.nome = nome
                esito.errore = errore
                esito.pronto.signal()
            }
        }
        while esito.pronto.wait(timeout: .now() + 0.25) == .timedOut {
            if annullato() { lavoro?.cancel(); throw CancellationError() }
            if !DispatchQueue.main.sync(execute: { file.device?.hasOpenSession ?? false }) { throw Telefono.scollegato() }
        }
        if let e = esito.errore { throw e }
        // il sistema può aggiungere l'estensione al nome chiesto
        if let n = esito.nome, n != a.lastPathComponent, !FileManager.default.fileExists(atPath: a.path) {
            try FileManager.default.moveItem(at: a.deletingLastPathComponent().appendingPathComponent((n as NSString).lastPathComponent), to: a)
        }
    }

    // MARK: eventi

    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        guard let d = device as? ICCameraDevice, d.transportType != ICDeviceTransport.transportTypeMassStorage.rawValue else { return } // schede e chiavette
        d.delegate = self
        collegati.append(d)
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) { togli(device) }
    func didRemove(_ device: ICDevice) { togli(device) }
    private func togli(_ d: ICDevice) {
        collegati.removeAll { $0 === d }
        inApertura.remove(ObjectIdentifier(d))
        completi.remove(ObjectIdentifier(d))
    }

    func device(_ device: ICDevice, didOpenSessionWithError error: Error?) {
        inApertura.remove(ObjectIdentifier(device)) // se non è riuscito, alla prossima ricerca si riprova
        if let error { Registro.scrivi(0, "Telefono: \(error.localizedDescription)") }
    }

    func device(_ device: ICDevice, didCloseSessionWithError error: Error?) { completi.remove(ObjectIdentifier(device)); inApertura.remove(ObjectIdentifier(device)) }
    func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) { completi.insert(ObjectIdentifier(device)) }
    func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) { completi.remove(ObjectIdentifier(device)) }
    func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {}
    func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveThumbnail thumbnail: CGImage?, for item: ICCameraItem, error: Error?) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceiveMetadata metadata: [AnyHashable: Any]?, for item: ICCameraItem, error: Error?) {}
    func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {}
    func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {}
}

#if PROVA
/// Una cartella per telefono; con dentro il file ".bloccato" il telefono è bloccato.
private final class TelefoniFinti: Telefoni_ {
    let base: URL
    init(_ b: URL) { base = b }
    func cerca() -> [Dispositivo] {
        ((try? FileManager.default.contentsOfDirectory(atPath: base.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted().map { Dispositivo(id: $0, nome: $0, leggibile: vivo($0), apple: $0.contains("iPhone")) }
    }
    func riposa(tranne inUso: Set<String>) {}
    func lascia(_ id: String) {}
    func vivo(_ id: String) -> Bool {
        let c = base.appendingPathComponent(id).path
        return FileManager.default.fileExists(atPath: c) && !FileManager.default.fileExists(atPath: c + "/.bloccato")
    }
    func elenco(_ id: String, annullato: () -> Bool) throws -> [FileTelefono] {
        guard vivo(id) else { throw Telefono.scollegato() }
        let radice = base.appendingPathComponent(id)
        return (FileManager.default.subpaths(atPath: radice.path) ?? []).sorted().compactMap {
            let u = radice.appendingPathComponent($0)
            guard let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]), v.isRegularFile == true else { return nil }
            return FileTelefono(percorso: $0, nome: u.lastPathComponent, peso: Int64(v.fileSize!), data: v.contentModificationDate, origine: u as NSURL)
        }
    }
    func copia(_ f: FileTelefono, _ a: URL, annullato: () -> Bool) throws {
        usleep(UInt32(ambiente["FINTO_LENTO"] ?? "0")! * 1000)
        if annullato() { throw CancellationError() }
        try Data(contentsOf: f.origine as! URL).write(to: a)
    }
}
#endif
