import Foundation

/// Testo italiano, o la sua versione inglese. Le traduzioni comuni stanno in src/Testi.cs: crea-app.sh le trasforma in Comuni.swift.
func T(_ testo: String) -> String { Testi.inglese ? Testi.soloMac[testo] ?? testiComuni[testo] ?? testo : testo }

func N(_ n: Int) -> String { n.formatted(.number.locale(Testi.locale)) }

enum Testi {
    private(set) static var inglese = false
    /// Per numeri e date.
    private(set) static var locale = Locale(identifier: "it_IT")

    /// "it", "en", oppure "" per seguire il Mac: italiano se il Mac è in italiano, altrimenti inglese.
    static func imposta(_ lingua: String) {
        let scelta = lingua.isEmpty ? String((Locale.preferredLanguages.first ?? "en").prefix(2)) : lingua
        inglese = scelta != "it"
        locale = !inglese ? Locale(identifier: "it_IT") : Locale.current.identifier.hasPrefix("en") ? .current : Locale(identifier: "en_US")
    }

    /// Testi che su Windows non ci sono, o che là si dicono in un altro modo.
    static let soloMac: [String: String] = [
        "Come il Mac": "Same as the Mac",
        "Apri all'accesso al Mac, in background, e riprendi i download interrotti degli account ricordati": "Open when you log in to the Mac, in the background, and resume interrupted downloads of remembered accounts",
        "Il Mac non permette l'apertura all'accesso. Controlla Impostazioni di Sistema > Generali > Elementi login.": "The Mac does not allow opening at login. Check System Settings > General > Login Items.",
        "In background il programma continua a lavorare e resta nel Dock: un clic sull'icona lo riapre.": "In the background the program keeps working and stays in the Dock: click its icon to reopen it.",
        "Il programma è gratis. Se ti è utile, puoi offrire un caffè a chi lo sviluppa.": "The program is free. If you find it useful, you can buy its developer a coffee.",
        "Non riesco ad avviare il motore di download.": "I can't start the download engine.",
        "3. Google ti scrive quando è pronta, dopo minuti o giorni. Scarica tutti i file nella cartella Download: li trovo da solo, anche se Safari li apre e lascia le cartelle \"Takeout\".": "3. Google emails you when it is ready, after minutes or days. Download all the files to your Downloads folder: I find them by myself, even if Safari opens them and leaves the \"Takeout\" folders.",
        "Alla fine restano solo foto e video: i file importati dell'esportazione vanno nel Cestino.": "In the end only photos and videos remain: the imported export files go to the Trash.",
        "). Scaricale e scegli di nuovo i file, oppure continua: quelli dell'esportazione saranno conservati.": "). Download them and choose the files again, or continue: the export files will be kept.",
        "Una cartella già aperta non dice di quante parti è fatta l'esportazione: controlla di averle scaricate tutte.": "An opened folder does not say how many parts the export has: check that you downloaded them all.",
        "I file dell'esportazione sono nel Cestino: svuotalo per liberare spazio.": "The export files are in the Trash: empty it to free space.",
        "File dell'esportazione nel Cestino: ": "Export files in the Trash: ",
        "File dell'esportazione conservati: ": "Export files kept: ",
        " I file dell'esportazione sono stati conservati.": " The export files were kept.",
        "il file è cambiato durante la lettura": "the file changed while it was being read",
        "Scegli i file .zip o le cartelle \"Takeout\" dell'esportazione.": "Choose the .zip files or the \"Takeout\" folders of the export.",
        "Tocca \"Autorizza\" quando chiede se fidarsi di questo computer. I file arrivano in formato originale.": "Tap \"Trust\" when it asks whether to trust this computer. Files arrive in their original format.",
        "Apri la notifica della connessione USB e scegli \"Trasferimento foto\" o \"PTP\": con \"Trasferimento di file\" il Mac non lo vede. Alcuni telefoni così mostrano solo le foto della fotocamera, non quelle di WhatsApp.": "Open the USB connection notification and choose \"Transfer photos\" or \"PTP\": with \"File transfer\" the Mac cannot see it. This way some phones show only the camera photos, not the WhatsApp ones.",
        "Passo ": "Step ",
        " di 4": " of 4",
        "Spazio libero: ": "Free space: ",
        "Chiudi": "Close",
        "Modifica": "Edit",
        "Finestra": "Window",
        "Impostazioni…": "Settings…",
        "Nascondi Media Online Extractor": "Hide Media Online Extractor",
        "Nascondi altre": "Hide Others",
        "Esci da Media Online Extractor": "Quit Media Online Extractor",
        "Informazioni su Media Online Extractor": "About Media Online Extractor",
        "Ripristina": "Redo",
        "Taglia": "Cut",
        "Copia": "Copy",
        "Incolla": "Paste",
        "Seleziona tutto": "Select All",
        "Riduci a icona": "Minimize",
        "Mostra la finestra": "Show Window",
        "Annulla modifica": "Undo"
    ]
}
