// Solo nella versione di prova: percorre le pagine con il motore finto e fotografa la finestra in FINTO_GIRO.
import SwiftUI

@MainActor enum Giro {
    private static var p: Programma!
    private static var uscita: URL!

    static func avvia(_ programma: Programma) {
        guard let dove = ambiente["FINTO_GIRO"] else { return }
        p = programma
        uscita = URL(fileURLWithPath: dove)
        Task {
            await percorri()
            NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0) // chiesta da qui dentro bloccherebbe l'attesa della chiusura
        }
    }

    private static func foto(_ nome: String) async {
        try? await Task.sleep(nanoseconds: 500_000_000)
        let v = p.finestra.contentView!, b = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: b)
        try! b.representation(using: .png, properties: [:])!.write(to: uscita.appendingPathComponent(nome + ".png"))
    }

    private static func attendi(_ f: () -> Bool) async {
        for _ in 0..<1000 where !f() { try? await Task.sleep(nanoseconds: 20_000_000) }
    }

    private static func percorri() async {
        let e = p.elenco!, a = e.scelto!
        aspetto("chiaro")
        await foto("01-accesso")
        a.scriviEmail("cliente.prova@example.com")
        a.password = "sbagliata"
        await a.accedi()
        await foto("02-attesa")
        await attendi { a.erroreAccesso != nil }
        await foto("03-errore")
        a.password = "giusta"
        await a.accedi()
        await attendi { a.passo == .codice }
        await foto("04-codice")
        a.codice = "123456"
        a.inviaCodice()
        await attendi { a.conteggiChiusi && a.video == 936 }
        a.destinazione = ambiente["FINTO_LAVORO"]! + "/Foto"
        await foto("05-riepilogo")
        p.pannelli.aperto = .opzioni
        await a.leggiElenchi()
        await attendi { a.album != nil }
        await foto("06-opzioni")
        p.pannelli.aperto = .impostazioni
        await foto("07-impostazioni")
        p.pannelli.aperto = nil
        await a.scegli(nil)
        await attendi { a.conteggiChiusi }
        a.ricorda = true
        await a.scarica()
        await attendi { a.contati > 120 }
        await foto("08-download")
        p.pannelli.aperto = .chiusura
        await foto("09-chiusura")
        p.pannelli.aperto = nil
        await attendi { a.esito == .finito }
        try? await Task.sleep(nanoseconds: 800_000_000)
        await foto("10-fine")
        e.aggiungi()
        let g = e.scelto!
        g.scriviEmail("mario.rossi@gmail.com")
        await foto("11-google")
        await g.accedi()
        await foto("12-esportazione")
        e.aggiungiTelefono()
        await foto("13-telefono")
        p.pannelli.impostazioni.tema = "scuro"
        aspetto("scuro")
        await foto("14-telefono-scuro")
        e.scelto = a
        await foto("15-fine-scura")
        p.pannelli.aperto = .impostazioni
        await foto("16-impostazioni-scure")
        p.finestra.setContentSize(NSSize(width: 900, height: 480))
        await foto("17-impostazioni-minima")
        p.pannelli.aperto = nil
        aspetto("chiaro")
        e.scelto = g
        await foto("18-esportazione-minima")
    }
}
