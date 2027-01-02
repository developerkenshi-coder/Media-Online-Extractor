// Prove senza finestra: account, motore finto, Takeout, telefoni finti. Le avvia mac/prova.sh, che prepara le cartelle.
import Foundation
import ImageIO
import UniformTypeIdentifiers

setbuf(stdout, nil)
let lavoro = URL(fileURLWithPath: ambiente["FINTO_LAVORO"]!)
let download = Takeout.cartellaDownload, cestino = URL(fileURLWithPath: ambiente["FINTO_CESTINO"]!), cavo = URL(fileURLWithPath: ambiente["FINTO_TELEFONO"]!)
let fm = FileManager.default
var errori = 0

func uguale<V: Equatable>(_ nome: String, _ avuto: V, _ atteso: V) {
    if avuto == atteso { print("  ok: \(nome)"); return }
    errori += 1
    print("  ERRORE: \(nome)\n    avuto:  \(avuto)\n    atteso: \(atteso)")
}

@MainActor func attendi(_ nome: String, _ secondi: Double = 90, riga: Int = #line, _ f: () -> Bool) async {
    let fine = Date().addingTimeInterval(secondi)
    while !f() {
        if Date() > fine { errori += 1; print("  ERRORE: tempo scaduto (riga \(riga)): \(nome)"); return }
        try? await Task.sleep(nanoseconds: 20_000_000)
    }
}

func file(_ c: URL) -> [String] {
    (fm.subpaths(atPath: c.path) ?? []).filter { !Takeout.cartella(c.appendingPathComponent($0)) }.map(\.precomposedStringWithCanonicalMapping).sorted()
}
func testo(_ u: URL) -> String { (try? String(contentsOf: u, encoding: .utf8)) ?? "(manca)" }
func scrivi(_ u: URL, _ d: Data, _ data: Date? = nil) {
    try! fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! d.write(to: u)
    if let data { try! fm.setAttributes([.modificationDate: data], ofItemAtPath: u.path) }
}
func scenario(_ s: String) { setenv("FINTO_SCENARIO", s, 1) }
func quando(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }
func processi() -> String {
    let p = Process(), u = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
    p.arguments = ["-f", "motore-finto.py.*" + Dati.cartella.path]
    p.standardOutput = u
    try! p.run()
    p.waitUntilExit()
    return String(decoding: u.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
}

func jpeg(_ rosso: CGFloat, _ data: String? = nil) -> Data {
    let c = CGContext(data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(CGColor(red: rosso, green: 0.4, blue: 0.3, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
    let d = NSMutableData(), i = CGImageDestinationCreateWithData(d, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(i, c.makeImage()!, data.map { [kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: $0]] as CFDictionary })
    CGImageDestinationFinalize(i)
    return d as Data
}
func proprieta(_ u: URL, _ gruppo: CFString, _ nome: CFString) -> String {
    let p = CGImageSourceCreateWithURL(u as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [CFString: Any]
    return (p?[gruppo] as? [CFString: Any])?[nome].map { "\($0)" } ?? "(manca)"
}

// MARK: iCloud

@MainActor func collega(_ e: Elenco, _ email: String, _ dest: String) async -> Account {
    let a = e.scelto!
    a.scriviEmail(email)
    a.password = "giusta"
    await a.accedi()
    await attendi("codice") { a.passo == .codice }
    a.codice = "123456"
    a.inviaCodice()
    await attendi("conteggi") { a.video == 936 && a.conteggiChiusi }
    a.destinazione = lavoro.appendingPathComponent(dest).path
    return a
}

@MainActor func flusso() async {
    print("iCloud, percorso completo")
    uguale("motore scaricato da Internet: usa una copia", [Motore.eseguibile.lastPathComponent, "\(getxattr(Motore.eseguibile.path, "com.apple.quarantine", nil, 0, 0, 0))"], ["icloudpd", "-1"])
    let e = Elenco(), a = e.scelto!
    uguale("nessun errore all'apertura", a.erroreAccesso, nil)
    await a.accedi()
    uguale("senza email", a.erroreAccesso, "Scrivi l'indirizzo email completo dell'account.")
    a.scriviEmail("cliente.prova@example.com")
    await a.accedi()
    uguale("senza password", a.erroreAccesso, "Scrivi la password dell'account Apple.")
    a.password = "sbagliata"
    await a.accedi()
    await attendi("password errata") { a.erroreAccesso != nil }
    uguale("password errata", a.erroreAccesso, "Email o password non corretti.")
    a.password = "bloccata"
    await a.accedi()
    await attendi("account bloccato") { a.erroreAccesso != nil }
    uguale("account bloccato", a.erroreAccesso, "Apple ha bloccato l'account per sicurezza. Va sbloccato su iforgot.apple.com.")
    a.password = "giusta"
    await a.accedi()
    await attendi("codice") { a.passo == .codice }
    uguale("numeri per l'SMS", a.telefoni.map(\.numero), ["(•••) •••-••12", "(•••) •••-••89"])
    a.codice = "999999"
    a.inviaCodice()
    await attendi("codice errato") { a.erroreCodice != nil }
    uguale("codice errato", a.erroreCodice, "Codice non corretto. Apple ne ha inviato uno nuovo: usa l'ultimo arrivato.")
    a.inviaSms(a.telefoni[0])
    await attendi("sms") { a.istruzioniCodice.contains("via SMS") }
    uguale("sms", a.istruzioniCodice, "Scrivi il codice di 6 cifre arrivato via SMS al numero (•••) •••-••12.")
    a.codice = "123456"
    a.inviaCodice()
    await attendi("conteggi") { a.video == 936 && a.conteggiChiusi }
    uguale("conteggi", a.totale, 12480)
    uguale("password dimenticata", a.password, "")
    uguale("cartella proposta", a.destinazione, ambiente["FINTO_IMMAGINI"]! + "/Foto iCloud/cliente.prova")
    let dest = lavoro.appendingPathComponent("destinazione à €")
    a.destinazione = dest.path
    await a.scarica()
    await attendi("metà") { a.contati > 80 }
    await a.ferma()
    uguale("fermato", a.titolo, "Download fermato")
    uguale("nessun motore rimasto", processi(), "")
    let fermi = file(dest).count
    try? await Task.sleep(nanoseconds: 300_000_000)
    uguale("fermo davvero", file(dest).count, fermi)
    await a.scarica()
    await attendi("fine") { a.esito == .finito }
    uguale("fine", "\(a.titolo) \(a.percento)% \(a.contati)/\(a.daContare), salvati \(a.salvati)", "Tutto scaricato 100% 240/240, salvati \(240 - fermi)")
    uguale("cartelle", Set(file(dest).map { ($0 as NSString).deletingLastPathComponent }), ["2026/12"])
    await e.chiudi()
    uguale("nessuna sessione rimasta", file(Dati.cartella).filter { $0.corrisponde(#"account\d"#) }, [])
    for p in ["giusta", "sbagliata", "123456"] { uguale("\"\(p)\" mai su disco né negli argomenti", (testo(Registro.file) + testo(URL(fileURLWithPath: ambiente["FINTO_TRACCIA"]!))).contains(p), false) }
}

@MainActor func scenari() async {
    print("iCloud, scenari")
    for (s, attesa) in [("falliti", "Mancano alcuni file"), ("pieno", "Spazio esaurito"), ("caduta", "Download interrotto")] {
        scenario("")
        let e = Elenco(), a = await collega(e, "anna@example.com", "foto-\(s)")
        scenario(s)
        await a.scarica()
        await attendi(s) { a.esito != .attivo }
        uguale(s, a.titolo, attesa)
        if s == "falliti" { uguale("nota", a.nota, "3 file non sono stati scaricati. Premi Riprendi per riprovare solo quelli. Se restano fuori, possono essere danneggiati su iCloud.") }
        if s == "caduta" { uguale("nota", a.nota, "Connessione a iCloud non riuscita. Controlla Internet e riprova.") }
        scenario("")
        await a.scarica()
        await attendi("ripresa") { a.esito == .finito }
        uguale("ripreso", file(URL(fileURLWithPath: a.cartella)).count, 240)
        await e.chiudi()
    }
    scenario("adp")
    var e = Elenco()
    _ = await collega(e, "anna@example.com", "foto-adp")
    print("  ok: Protezione avanzata dei dati, consenso chiesto e dato")
    await e.chiudi()
    scenario("adpscade")
    e = Elenco()
    let a = e.scelto!
    a.scriviEmail("anna@example.com")
    a.password = "giusta"
    await a.accedi()
    await attendi("codice") { a.passo == .codice }
    a.codice = "123456"
    a.inviaCodice()
    await attendi("consenso scaduto") { a.erroreAccesso != nil }
    uguale("consenso scaduto", a.erroreAccesso, "La richiesta non è stata approvata in tempo. Riprova e approvala su iPhone, iPad o Mac.")
    await e.chiudi()
    scenario("")
}

@MainActor func periodico() async {
    print("iCloud, controllo periodico")
    let e = Elenco(), a = await collega(e, "anna@example.com", "foto-periodico")
    a.minuti = 30
    setenv("FINTO_MINUTO", "0.1", 1) // tre secondi
    await a.scarica()
    await attendi("attesa") { a.prossimo != nil }
    uguale("in attesa", "\(a.titolo) | \(a.riassunto) | \(a.nota ?? "")", "Tutto scaricato | Completato, continuo a controllare | Prossimo controllo tra 1 min. Lascia aperto il programma.")
    uguale("motore chiuso durante l'attesa", processi(), "")
    try! fm.removeItem(at: URL(fileURLWithPath: a.cartella).appendingPathComponent("2026/12/IMG_0007.HEIC"))
    scenario("caduta")
    await attendi("secondo giro") { a.titolo == "In attesa di riprovare" }
    uguale("caduta, riprova da solo", a.nota?.hasSuffix("\nConnessione a iCloud non riuscita. Controlla Internet e riprova."), true)
    scenario("")
    await attendi("terzo giro") { a.completato }
    uguale("foto tornata", file(URL(fileURLWithPath: a.cartella)).count, 240)
    await a.ferma()
    uguale("fermato", a.titolo, "Download fermato")
    unsetenv("FINTO_MINUTO")
    await e.chiudi()
}

@MainActor func insieme() async {
    print("Più account insieme")
    let e = Elenco(), a = await collega(e, "mario@example.com", "insieme-1")
    e.aggiungi()
    let b = await collega(e, "anna@example.com", "insieme-1")
    await b.scarica()
    uguale("stessa cartella", b.erroreRiepilogo, "Un altro account usa già questa cartella. Scegline una diversa.")
    b.destinazione = lavoro.appendingPathComponent("insieme-2").path
    e.aggiungi()
    e.scelto.scriviEmail("mario@example.com")
    e.scelto.password = "giusta"
    await e.scelto.accedi()
    uguale("doppione", e.scelto.erroreAccesso, "Questo account è già nell'elenco.")
    uguale("pronti", e.pronti, 2)
    e.scaricaTutti()
    await attendi("tutti e due in corso") { a.contati > 10 && b.contati > 10 }
    await attendi("stato complessivo") { e.insieme != nil && e.percento != nil }
    await attendi("fine") { a.esito == .finito && b.esito == .finito }
    for (x, d) in [(a, "insieme-1"), (b, "insieme-2")] {
        let c = lavoro.appendingPathComponent(d)
        uguale("foto di \(x.email)", file(c).filter { testo(c.appendingPathComponent($0)) == x.email }.count, 240)
    }
    await e.togli(a)
    uguale("tolto", e.account.map(\.nome), ["anna@example.com", "mario@example.com"])
    await e.chiudi()
}

@MainActor func opzioni() async {
    print("Opzioni")
    let agente = Dati.cartella.appendingPathComponent("LaunchAgents/io.github.developerkenshi-coder.media-online-extractor.plist")
    uguale("apertura all'accesso, macOS 12", [Avvio.attivo, Avvio.imposta(true), Avvio.attivo], [false, true, true])
    uguale("che cosa apre", (NSDictionary(contentsOf: agente)?["ProgramArguments"] as? [String])?.last, "--in-background")
    uguale("tolta", [Avvio.imposta(false), Avvio.attivo], [true, false])
    let e = Elenco(), a = await collega(e, "mario@example.com", "opzioni")
    await a.leggiElenchi()
    await attendi("elenchi") { a.album != nil }
    uguale("librerie e album", (a.librerie ?? []) + (a.album ?? []), ["SharedSync-1234-ABCD", "Videos", "Favorites", "Vacanze à €"])
    await a.scegli(Scelte(tipo: .soloFoto, dal: "2025-02-01", al: "2025-12-31", fonti: ["lib:SharedSync-1234-ABCD", "alb:Vacanze à €"]))
    await attendi("conteggi") { a.conteggiChiusi && a.totale == 50 }
    await a.scarica()
    await attendi("fine") { a.esito == .finito }
    uguale("elementi", "\(a.contati)/\(a.daContare)", "50/50")
    uguale("file", file(URL(fileURLWithPath: a.cartella)).count, 50)
    let riga = testo(URL(fileURLWithPath: ambiente["FINTO_TRACCIA"]!)).split(separator: "\n").last!
    let filtri = "--directory|\(a.cartella)|--skip-videos|--skip-created-before|2025-02-01|--skip-created-after|2026-01-01|--set-exif-datetime"
    uguale("argomenti del motore", String(riga[riga.range(of: "--username")!.lowerBound...]),
           "--username|mario@example.com|--library=SharedSync-1234-ABCD|\(filtri)|--username|mario@example.com|--album=Vacanze à €|\(filtri)")
    a.cambiaCartella()
    setenv("FINTO_SPAZIO", "1000000", 1)
    a.destinazione = lavoro.appendingPathComponent("opzioni-2").path
    await a.scarica()
    uguale("poco spazio", a.erroreRiepilogo?.hasPrefix("Lo spazio potrebbe non bastare: servono circa 0,2 GB e sono liberi 0,0 GB."), true)
    await a.scarica()
    uguale("seconda pressione", a.passo == .download, true)
    setenv("FINTO_SPAZIO", "900000000000", 1)
    await e.chiudi()
}

@MainActor func ricorda() async {
    print("Account ricordati")
    var e = Elenco(), a = await collega(e, "mario@example.com", "ricordata")
    a.ricorda = true
    e.aggiungi()
    _ = await collega(e, "anna@example.com", "non-ricordata")
    await e.chiudi()
    uguale("sessioni rimaste, solo cifrate", file(Dati.cartella).filter { $0.corrisponde(#"account\d"#) }, ["account1.dat"])
    uguale("sessione illeggibile", String(decoding: (try? Data(contentsOf: Dati.cartella.appendingPathComponent("account1.dat"))) ?? Data(), as: UTF8.self).contains("xxxx"), false)
    uguale("password mai salvata", testo(Dati.cartella.appendingPathComponent("account.json")).contains("giusta"), false)
    uguale("cartella privata", (try! fm.attributesOfItem(atPath: Dati.cartella.path))[.posixPermissions] as? Int, 0o700)

    e = Elenco()
    a = e.scelto
    await attendi("riaperto") { a.video == 936 && a.conteggiChiusi }
    uguale("riaperto senza password", "\(e.account.count) \(a.email) \(a.destinazione)", "1 mario@example.com \(lavoro.path)/ricordata")
    await a.scarica()
    await attendi("metà") { a.contati > 40 }
    await e.chiudi()
    uguale("nessun motore rimasto", processi(), "")
    uguale("chiuso a metà", file(URL(fileURLWithPath: a.cartella)).count < 240, true)

    e = Elenco()
    a = e.scelto
    await attendi("ripreso da solo") { a.esito == .finito && a.completato }
    uguale("ripreso da solo", file(URL(fileURLWithPath: a.cartella)).count, 240)
    await e.chiudi()

    try! fm.removeItem(at: Dati.cartella.appendingPathComponent("account1.dat")) // come una sessione Apple scaduta
    e = Elenco()
    a = e.scelto
    await attendi("scaduta") { a.erroreAccesso != nil }
    uguale("scaduta", a.erroreAccesso, "La sessione Apple è scaduta. Scrivi di nuovo la password.")
    a.ricorda = false
    await e.chiudi()
    uguale("dimenticato", testo(Dati.cartella.appendingPathComponent("account.json")), "[]")
}

// MARK: Takeout

let radice = "Takeout/Google Foto", anno = "Takeout/Google Foto/Foto da 2024"

func creaZip(_ nome: String, _ voci: [String: Data], _ opzioni: String...) {
    let p = Process(), i = Pipe()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    p.arguments = ["python3", ambiente["FINTO_ZIP"]!, download.appendingPathComponent(nome).path] + opzioni
    p.standardInput = i
    try! p.run()
    try! i.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: voci.mapValues { $0.base64EncodedString() }))
    try! i.fileHandleForWriting.close()
    p.waitUntilExit()
}
func json(_ titolo: String, _ mese: Int) -> Data {
    Data("{\"title\":\"\(titolo)\",\"photoTakenTime\":{\"timestamp\":\"\(Int(quando(String(format: "2024-%02d-15T12:00:00Z", mese)).timeIntervalSince1970))\",\"formatted\":\"x\"}}".utf8)
}
func d(_ s: String) -> Data { Data(s.utf8) }
func svuota(_ c: URL) { for f in try! fm.contentsOfDirectory(atPath: c.path) { try! fm.removeItem(at: c.appendingPathComponent(f)) } }
func inDownload() -> [String] { try! fm.contentsOfDirectory(atPath: download.path).sorted() }

let lungo = "Screenshot_20240115-101010_Una app con nome lungo.jpg"
var primaParte: [String: Data] { [
    "Takeout/archive_browser.html": d("<html>"),
    "\(anno)/IMG_0001.jpg": d("uno"), "\(anno)/IMG_0001-modificato.jpg": d("uno modificata"),
    "\(anno)/IMG_0002.jpg": d("due"), "\(anno)/IMG_0002.jpg.supplemental-metadata.json": json("IMG_0002.jpg", 6),
    "\(anno)/IMG_0002(1).jpg": d("due diversa"), "\(anno)/IMG_0002.jpg.supplemental-metadata(1).json": json("IMG_0002.jpg", 6),
    "\(anno)/\(lungo)": d("lungo"), "\(anno)/\(lungo.prefix(46)).json": json(lungo, 1),
    "\(anno)/video.mp4": d("video"), "\(anno)/video.mp4.supplemental-metadata.json": json("video.mp4", 7),
    "\(anno)/IMG_0003.HEIC": d("live"), "\(anno)/IMG_0003.HEIC.supplemental-meta.json": json("IMG_0003.HEIC", 8), "\(anno)/IMG_0003.MP4": d("live video"),
    "\(anno)/orfana.png": d("orfana"),
    "\(radice)/Vacanze/metadati.json": d("{\"title\":\"Vacanze\"}"), "\(radice)/Vacanze/IMG_0002.jpg": d("due"), "\(radice)/Vacanze/../../../fuori.jpg": d("fuori")
] }
let secondaParte = ["\(anno)/IMG_0001.jpg.supplemental-metadata.json": json("IMG_0001.jpg", 5)]
let attesi = ["2024/01/\(lungo)", "2024/05/IMG_0001-modificato.jpg", "2024/05/IMG_0001.jpg", "2024/06/IMG_0002 (2).jpg", "2024/06/IMG_0002.jpg", "2024/07/video.mp4",
              "2024/08/IMG_0003.HEIC", "2024/08/IMG_0003.MP4", "2024/Senza mese/orfana.png", "Senza data/fuori.jpg"].sorted()

/// Aspetta che li trovi da solo, li legge e li importa.
@MainActor func importa(_ a: Account, _ quanti: Int, _ titolo: String = "Tutto scaricato") async {
    a.cambiaFile()
    await attendi("\(quanti) file trovati") { a.file.count == quanti }
    await a.usaFile()
    guard a.pronto else { errori += 1; print("  ERRORE: non pronto: \(a.erroreEsportazione ?? "")"); return }
    await a.scarica()
    uguale("esito", a.titolo, titolo)
}

@MainActor func google() async {
    print("Google Takeout")
    let e = Elenco(), a = e.scelto!
    a.scriviEmail("mario@example.com")
    uguale("example.com", a.google, false)
    a.scriviEmail("mario@gmail.com")
    uguale("gmail.com", a.google, true)
    await a.accedi()
    let dest = lavoro.appendingPathComponent("google à €")
    creaZip("takeout-20260101T101010Z-001.zip", primaParte)
    creaZip("takeout-20260101T101010Z-002.zip", secondaParte)
    await attendi("zip trovati") { a.file.count == 2 }
    await a.usaFile()
    uguale("conteggi", "\(a.totale)/\(a.video)", "11/2")
    a.destinazione = dest.path
    await a.scarica()
    uguale("file importati", file(dest), attesi)
    uguale("data del file", (try! fm.attributesOfItem(atPath: dest.path + "/2024/05/IMG_0001.jpg"))[.modificationDate] as? Date, quando("2024-05-15T12:00:00Z"))
    uguale("contenuti degli omonimi", ["IMG_0002.jpg", "IMG_0002 (2).jpg"].map { testo(dest.appendingPathComponent("2024/06/" + $0)) }.sorted(), ["due", "due diversa"])
    uguale("zip nel Cestino", [inDownload().count, file(cestino).count], [0, 2])
    uguale("nota", a.nota, "I file dell'esportazione sono nel Cestino: svuotalo per liberare spazio. Foto e video senza la data di Google: 2, in \"Senza mese\" o \"Senza data\".")

    svuota(cestino)
    creaZip("takeout-20260101T101010Z-001.zip", primaParte)
    creaZip("takeout-20260101T101010Z-002.zip", secondaParte)
    try! fm.removeItem(at: dest.appendingPathComponent("2024/07/video.mp4"))
    await importa(a, 2)
    uguale("seconda importazione, torna solo il file cancellato", a.salvati, 1)
    uguale("nessun doppione", file(dest), attesi)

    print("Google Takeout, zip già aperti da Safari")
    svuota(cestino)
    for (nome, voci) in [("Takeout", primaParte), ("Takeout 2", secondaParte)] {
        for (k, v) in voci where !k.contains("..") { scrivi(download.appendingPathComponent(nome + k.dropFirst("Takeout".count)), v) }
    }
    scrivi(download.appendingPathComponent("Takeout/.DS_Store"), d("x"))
    scrivi(download.appendingPathComponent("takeout-ricette/torta.txt"), d("non è un'esportazione"))
    let dest2 = lavoro.appendingPathComponent("google-cartelle")
    a.cambiaFile()
    a.destinazione = dest2.path
    await importa(a, 2)
    uguale("file importati", file(dest2), attesi.filter { !$0.contains("fuori") })
    uguale("foto senza data: le cartelle restano", inDownload(), ["Takeout", "Takeout 2", "takeout-ricette"])
    try! fm.removeItem(at: download.appendingPathComponent("\(anno)/orfana.png"))
    await importa(a, 2)
    uguale("niente di nuovo", a.salvati, 0)
    uguale("cartelle nel Cestino", [inDownload(), try! fm.contentsOfDirectory(atPath: cestino.path).sorted()], [["takeout-ricette"], ["Takeout", "Takeout 2"]])
    a.cambiaFile()
    a.scegliFile([download.appendingPathComponent("takeout-ricette").path])
    await a.usaFile()
    uguale("cartella qualunque rifiutata", a.erroreEsportazione, "Scegli i file .zip o le cartelle \"Takeout\" dell'esportazione.")
    svuota(download)
    svuota(cestino)
    a.cambiaFile()
    a.destinazione = dest.path

    print("Google Takeout, dati dentro i JPEG")
    let nuda = jpeg(0.1), info = d("{\"title\":\"nuda.jpg\",\"description\":\"Gita à mare\",\"photoTakenTime\":{\"timestamp\":\"1710504000\"},\"geoData\":{\"latitude\":-45.5,\"longitude\":9.25,\"altitude\":120.0}}")
    let bilder = "Takeout/Bilder/Bilder von 2024"
    creaZip("takeout-20260110T101010Z-001.zip", ["\(bilder)/nuda.jpg": nuda, "\(bilder)/nuda.jpg.supplemental-metadata.json": info, "\(bilder)/datata.jpg": jpeg(0.9, "2022:03:04 05:06:07")])
    await importa(a, 1)
    let f = dest.appendingPathComponent("2024/03/nuda.jpg")
    let locale = DateFormatter()
    locale.dateFormat = "yyyy:MM:dd HH:mm:ss"
    uguale("data scritta", proprieta(f, kCGImagePropertyExifDictionary, kCGImagePropertyExifDateTimeOriginal), locale.string(from: Date(timeIntervalSince1970: 1710504000)))
    // lo stesso campo, che macOS legge come IPTC o come TIFF a seconda della versione
    let descrizioni = [proprieta(f, kCGImagePropertyIPTCDictionary, kCGImagePropertyIPTCCaptionAbstract), proprieta(f, kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFImageDescription)]
    uguale("descrizione scritta", descrizioni.contains("Gita à mare"), true)
    uguale("posizione scritta", [kCGImagePropertyGPSLatitudeRef, kCGImagePropertyGPSLatitude, kCGImagePropertyGPSLongitudeRef, kCGImagePropertyGPSLongitude, kCGImagePropertyGPSAltitude].map { proprieta(f, kCGImagePropertyGPSDictionary, $0) }, ["S", "45.5", "E", "9.25", "120"])
    uguale("immagine intatta", try! Data(contentsOf: f).suffix(300), nuda.suffix(300))
    uguale("data letta dalla foto", fm.fileExists(atPath: dest.path + "/2022/03/datata.jpg"), true)
    try! fm.removeItem(at: Dati.cartella.appendingPathComponent("importati.txt")) // anche senza indice, la foto completata si riconosce
    svuota(cestino)
    creaZip("takeout-20260110T101010Z-001.zip", ["\(bilder)/nuda.jpg": nuda, "\(bilder)/nuda.jpg.supplemental-metadata.json": info])
    await importa(a, 1)
    uguale("foto completata, di nuovo", a.salvati, 0)

    print("Google Takeout, zip oltre i 4 GB e parti arrivate dopo")
    func film(_ s: String) -> Data { Data([0, 0, 0, 24]) + d(s) }
    let due = ["\(anno)/tardi.jpg": d("tardi"), "\(anno)/PXL_1.RAW-01.MP.COVER": film("ftypisom resto del video")]
    creaZip("takeout-20260115T101010Z-002.zip", due)
    await importa(a, 1)
    uguale("senza la prima parte", ["tardi.jpg", "PXL_1.RAW-01.MP.COVER.mp4"].map { fm.fileExists(atPath: dest.path + "/2024/Senza mese/" + $0) }, [true, true])
    uguale("zip conservato", inDownload().count, 1)
    creaZip("takeout-20260115T101010Z-001.zip", [
        "\(anno)/tardi.jpg.supplemental-metadata.json": json("tardi.jpg", 10), "\(anno)/PXL_1.RAW-01.MP.COVER.jpg.supplemental-metadata.json": json("PXL_1.RAW-01.MP.COVER.jpg", 10),
        "\(anno)/IMG_7_MP": film("ftypqt  resto"), "\(anno)/IMG_8_MP": film("wide resto"), "\(anno)/PXL_2.MP": film("ftypisom resto del video"), "\(anno)/PXL_2.MP.jpg": d("foto mossa"),
        "\(anno)/PXL_2.MP.jpg.supplemental-metadata.json": json("PXL_2.MP.jpg", 11), "\(anno)/grande à.jpg": d(String(repeating: "grande", count: 50000)), "\(anno)/grande à.jpg.supplemental-metadata.json": json("grande à.jpg", 12)
    ], "zip64")
    await importa(a, 2)
    uguale("zip64, conteggi", "\(a.totale)/\(a.video) salvati \(a.salvati)", "7/4 salvati 7")
    uguale("zip64, file", file(dest).filter { $0.corrisponde(#"2024/1|Senza mese"#) && !$0.contains("orfana") }.map { String($0.dropFirst(5)) },
           ["10/PXL_1.RAW-01.MP.COVER.mp4", "10/tardi.jpg", "11/PXL_2.MP.jpg", "11/PXL_2.MP.mp4", "12/grande à.jpg", "Senza mese/IMG_7_MP.mov", "Senza mese/IMG_8_MP.mov"])
    uguale("zip64, contenuto", testo(dest.appendingPathComponent("2024/12/grande à.jpg")), String(repeating: "grande", count: 50000))

    print("Google Takeout, zip da conservare")
    svuota(download)
    creaZip("takeout-20260202T101010Z-001.zip", ["\(anno)/a.jpg": d("a"), "Takeout/Drive/documento.docx": d("x")])
    creaZip("takeout-20260203T101010Z-001.zip", ["\(anno)/b.jpg": d("b"), "\(anno)/c.xyz": d("x")])
    creaZip("takeout-20260204T101010Z-001.zip", ["\(anno)/d.jpg": d("d")])
    await importa(a, 3)
    uguale("avvertenza", a.notaRiepilogo, "Alla fine restano solo foto e video: i file importati dell'esportazione vanno nel Cestino. Restano quelli che contengono anche dati di altri servizi Google. Restano quelli con file che non riconosco come foto o video.")
    uguale("zip con altri dati", inDownload(), ["takeout-20260202T101010Z-001.zip", "takeout-20260203T101010Z-001.zip"])
    svuota(download)
    try! d("troncato").write(to: download.appendingPathComponent("takeout-20260206T101010Z-001.zip"))
    a.cambiaFile()
    await attendi("troncato") { a.file.count == 1 }
    await a.usaFile()
    uguale("zip troncato", a.erroreEsportazione, "Il file takeout-20260206T101010Z-001.zip è incompleto o danneggiato. Scaricalo di nuovo.")
    svuota(download)
    creaZip("takeout-20260207T101010Z-001.zip", ["\(anno)/a-rotta.jpg": d("contenuto"), "\(anno)/b-gonfia.jpg": Data(count: 5_000_000), "\(anno)/sana.jpg": d("sana"), "\(anno)/prolissa.jpg": d("prolissa"),
        "\(anno)/prolissa.jpg.supplemental-metadata.json": d("{\"x\":\"" + String(repeating: "x", count: 1_500_000) + "\"," + String(decoding: json("prolissa.jpg", 9), as: UTF8.self).dropFirst())])
    let z = download.appendingPathComponent("takeout-20260207T101010Z-001.zip")
    var b = try! Data(contentsOf: z)
    func voce(_ nome: String) -> Int { b.range(of: d("\(anno)/\(nome)"), options: .backwards)!.lowerBound - 46 }
    b[voce("a-rotta.jpg") + 16] ^= 1 // l'impronta attesa non è quella del contenuto
    let gonfia = voce("b-gonfia.jpg") + 24
    b.replaceSubrange(gonfia..<(gonfia + 4), with: [100, 0, 0, 0]) // dichiara 100 byte ed è di 5 MB
    try! b.write(to: z)
    await importa(a, 1, "Mancano alcuni file")
    uguale("nota", a.nota, "2 file non sono stati scaricati. Premi Riprendi per riprovare solo quelli. I file dell'esportazione sono stati conservati.")
    uguale("zip con errori conservato", inDownload().count, 1)
    uguale("sane salvate, rotte no", file(dest).filter { $0.corrisponde(#"rotta|gonfia|sana|prolissa|part"#) }, ["2024/Senza mese/prolissa.jpg", "2024/Senza mese/sana.jpg"])

    print("Google Takeout, fermata, ripresa e importazione automatica")
    svuota(download)
    creaZip("takeout-20260208T101010Z-001.zip", ["\(anno)/grande.mp4": Data(count: 700_000_000)])
    a.cambiaFile()
    await attendi("grande") { a.file.count == 1 }
    await a.usaFile()
    let corsa = Task { await a.scarica() }
    await attendi("parziale") { file(dest).contains { $0.hasSuffix("takeout-part") } }
    await a.ferma()
    await corsa.value
    uguale("fermata", "\(a.titolo), parziali \(file(dest).filter { $0.contains("part") }.count), zip \(inDownload().count)", "Download fermato, parziali 0, zip 1")
    await a.scarica()
    uguale("ripresa", (try? fm.attributesOfItem(atPath: dest.path + "/2024/Senza mese/grande.mp4"))?[.size] as? Int, 700_000_000)
    try? fm.removeItem(at: dest.appendingPathComponent("2024/Senza mese/grande.mp4"))
    svuota(cestino)
    var s = a.scelte
    s.automatico = true
    await a.scegli(s)
    creaZip("takeout-20260401T101010Z-001.zip", ["\(anno)/aprile.jpg": d("aprile")])
    await attendi("importata da sola") { inDownload().isEmpty && a.esito == .finito }
    uguale("importata da sola", fm.fileExists(atPath: dest.path + "/2024/Senza mese/aprile.jpg"), true)
    await e.chiudi()
}

// MARK: telefono

@MainActor func telefono() async {
    print("Telefoni")
    var e = Elenco()
    e.aggiungiTelefono()
    var a = e.scelto!
    await attendi("nessuno") { a.statoTelefono == "Nessun telefono, per ora." }
    let g = cavo.appendingPathComponent("Galaxy di Zoë")
    scrivi(g.appendingPathComponent(".bloccato"), d(""))
    await attendi("bloccato") { a.statoTelefono == "Trovato: Galaxy di Zoë. Sbloccalo e consenti l'accesso alle foto." }
    let marzo = quando("2024-03-15T12:00:00Z")
    for (f, c) in [("DCIM/Camera/20240310_120000.jpg", "galaxy uno"), ("DCIM/Camera/video.mp4", "galaxy video"), ("DCIM/.thumbnails/mini.jpg", "no"), ("DCIM/Camera/.trashed-1-x.jpg", "no"), ("DCIM/Camera/note.txt", "no"),
                   ("Pictures/Screenshots/schermata.png", "schermata"), ("Music/copertina.jpg", "no"), ("Android/data/app/cache.jpg", "no"), ("Pictures/Instagram/ig.jpg", "instagram"),
                   ("Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Images/IMG-1.jpg", "whatsapp"), ("Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Images/Sent/IMG-1.jpg", "whatsapp inviata"),
                   ("Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Stickers/s.webp", "no"), ("Android/media/com.whatsapp/WhatsApp/Media/.Statuses/stato.jpg", "no"),
                   ("Android/media/com.whatsapp.w4b/WhatsApp Business/Media/WhatsApp Business Images/IMG-2.jpg", "lavoro"), ("Android/media/org.telegram.messenger/Telegram/Telegram Images/tg.jpg", "telegram")] {
        scrivi(g.appendingPathComponent(f), d(c), marzo)
    }
    scrivi(g.appendingPathComponent("DCIM/Camera/exif.jpg"), jpeg(0.5, "2021:02:03 04:05:06"), marzo)
    let prima = file(g)
    try! fm.removeItem(at: g.appendingPathComponent(".bloccato"))
    await attendi("letto da solo") { a.conteggiChiusi }
    uguale("Android, conteggi", "\(a.totale)/\(a.video)", "9/1")
    uguale("cartella proposta", a.destinazione, ambiente["FINTO_IMMAGINI"]! + "/Foto dal telefono/Galaxy di Zoë")
    let dest = lavoro.appendingPathComponent("telefono")
    a.destinazione = dest.path
    a.ricorda = true
    await a.scarica()
    uguale("Android, file", file(dest), ["2021/02/exif.jpg", "2024/03/20240310_120000.jpg", "2024/03/schermata.png", "2024/03/video.mp4", "Instagram/2024/03/ig.jpg", "Telegram/2024/03/tg.jpg",
        "WhatsApp Business/Ricevute/2024/03/IMG-2.jpg", "WhatsApp/Mandate/2024/03/IMG-1.jpg", "WhatsApp/Ricevute/2024/03/IMG-1.jpg"])
    uguale("telefono intatto", file(g), prima.filter { $0 != ".bloccato" })
    scrivi(g.appendingPathComponent("DCIM/Camera/nuova.jpg"), d("nuova"), marzo)
    a.cambiaFile()
    await attendi("riletto") { a.conteggiChiusi && a.totale == 10 }
    await a.scarica()
    uguale("salvata solo la nuova", a.salvati, 1)

    let i = cavo.appendingPathComponent("iPhone")
    for (f, c) in [("202401__/IMG_0001.HEIC", "live"), ("202401__/IMG_0001.MOV", "live video"), ("202401__/IMG_0001.AAE", "modifiche"), ("DCIM/100APPLE/IMG_0001.HEIC", "omonima")] { scrivi(i.appendingPathComponent(f), d(c), marzo) }
    e.aggiungiTelefono()
    let b = e.scelto!
    await attendi("iPhone") { b.conteggiChiusi }
    uguale("iPhone, conteggi", "\(b.nome) \(b.totale)/\(b.video)", "iPhone 3/1")
    let dest2 = lavoro.appendingPathComponent("iphone")
    b.destinazione = dest2.path
    await b.scarica()
    uguale("iPhone, file", file(dest2), ["2024/03/IMG_0001 (2).HEIC", "2024/03/IMG_0001.HEIC", "2024/03/IMG_0001.MOV"])
    for n in 1...30 { scrivi(i.appendingPathComponent("202402__/IMG_1\(n).HEIC"), d("foto \(n)"), marzo) }
    b.cambiaFile()
    await attendi("riletto") { b.conteggiChiusi && b.totale == 33 }
    setenv("FINTO_LENTO", "50", 1)
    let corsa = Task { await b.scarica() }
    await attendi("in corso") { b.contati > 5 }
    try! fm.moveItem(at: i, to: lavoro.appendingPathComponent("scollegato"))
    await corsa.value
    uguale("cavo staccato", "\(b.titolo): \(b.nota ?? "")", "Importazione interrotta: Il telefono non è più raggiungibile. Ricollegalo e sbloccalo, poi riprova.")
    try! fm.moveItem(at: lavoro.appendingPathComponent("scollegato"), to: i)
    unsetenv("FINTO_LENTO")
    await b.scarica()
    uguale("ripresa", "\(b.titolo) \(file(dest2).count)", "Tutto scaricato 33")

    for n in ["Pixel", "Xiaomi"] { scrivi(cavo.appendingPathComponent(n + "/DCIM/Camera/x.jpg"), d(n), marzo) }
    e.aggiungiTelefono()
    let c = e.scelto!
    await attendi("due nuovi") { c.telefoniLiberi.count == 2 }
    uguale("sceglie l'utente", c.statoTelefono, "Scegli quale importare:")
    await e.importa(c.telefoniLiberi[1], da: c)
    uguale("elenco", e.account.map { "\($0.nome): \($0.riassunto)" }, ["Galaxy di Zoë: Completato", "iPhone: Completato", "Xiaomi: Pronto: 1 elementi"])
    await e.chiudi()

    e = Elenco()
    a = e.scelto
    await attendi("riaperto") { a.conteggiChiusi }
    await a.scarica()
    uguale("dopo la riapertura, niente di nuovo", "\(e.account.count) \(a.nome) \(a.salvati)", "1 Galaxy di Zoë 0")
    a.ricorda = false
    await e.chiudi()
}

@MainActor func varie() async {
    print("Varie")
    uguale("nomi pericolosi", ["a/b:c?.jpg", "con.jpg", ".nascosto.jpg", "..", "x. "].map(Importatore.pulisci), ["a_b_c_.jpg", "_con.jpg", "_.nascosto.jpg", "_", "x"])
    let n = Importatore.pulisci(String(repeating: "写", count: 120) + ".jpg")
    uguale("nome troppo lungo", n.utf8.count <= 200 && n.hasSuffix(".jpg"), true)
    for caso in [Data([0xFF, 0xD8]), Data([0xFF, 0xD8, 0xFF, 0xE1, 0, 2]), Data([0xFF, 0xD8, 0xFF, 0xE1, 0xFF, 0xFF, 0x45, 0x78, 0x69, 0x66, 0, 0, 0x49, 0x49, 42, 0, 255, 255, 255, 255])] + [jpeg(0.2, "2020:01:01 00:00:00")].flatMap({ j in stride(from: 1, to: min(j.count, 700), by: 7).map { j.prefix($0) } }) {
        _ = Metadati.completa(caso, .init(scatto: Date(), latitudine: 1, longitudine: 1, descrizione: "x")) // non deve cadere
    }
    print("  ok: JPEG troncati")
    uguale("dominio di Google", Dominio.riconosci("google.com"), .google)
    uguale("dominio qualunque", Dominio.riconosci("example.com"), nil)
    setenv("FINTO_AGGIORNAMENTO", lavoro.appendingPathComponent("rilascio.json").absoluteString, 1)
    try! d("{\"tag_name\":\"v9.8.7\"}").write(to: lavoro.appendingPathComponent("rilascio.json"))
    uguale("versione nuova", await Aggiornamenti.cerca(), "9.8.7")
    unsetenv("FINTO_AGGIORNAMENTO")
    Testi.imposta("en")
    uguale("inglese", T("Accedi") + " " + N(12480), "Sign in 12,480")
    Testi.imposta("it")
}

Testi.imposta("it")
Task { @MainActor in
    let solo = CommandLine.arguments.dropFirst()
    for (nome, prova) in [("varie", varie), ("flusso", flusso), ("scenari", scenari), ("periodico", periodico), ("insieme", insieme), ("opzioni", opzioni), ("ricorda", ricorda), ("google", google), ("telefono", telefono)] as [(String, @MainActor () async -> Void)]
        where solo.isEmpty || solo.contains(nome) { await prova() }
    print(errori == 0 ? "TUTTO BENE" : "ERRORI: \(errori)")
    exit(errori == 0 ? 0 : 1)
}
RunLoop.main.run()
