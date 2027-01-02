<div align="center">

<img src="docs/icona.png" width="96" alt="">

# Media Online Extractor

**Tutte le tue foto e i tuoi video sul computer, in ordine per anno e mese.**<br>
Da iCloud, da Google Foto e dal telefono, con un solo programma per Windows e per Mac.

[![Scarica per Windows](https://img.shields.io/badge/Scarica-Windows_10_e_11-0F766E?style=for-the-badge)](https://github.com/developerkenshi-coder/Media-Online-Extractor/releases/latest/download/Media.Online.Extractor.exe)
[![Scarica per Mac Apple Silicon](https://img.shields.io/badge/Scarica-Mac_Apple_Silicon-0F766E?style=for-the-badge)](https://github.com/developerkenshi-coder/Media-Online-Extractor/releases/latest/download/Media.Online.Extractor.Mac.Apple.Silicon.zip)
[![Scarica per Mac Intel](https://img.shields.io/badge/Scarica-Mac_Intel-0F766E?style=for-the-badge)](https://github.com/developerkenshi-coder/Media-Online-Extractor/releases/latest/download/Media.Online.Extractor.Mac.Intel.zip)

[![Versione](https://img.shields.io/github/v/release/developerkenshi-coder/Media-Online-Extractor?label=versione&color=0F766E)](https://github.com/developerkenshi-coder/Media-Online-Extractor/releases/latest)
[![Prove](https://img.shields.io/github/actions/workflow/status/developerkenshi-coder/Media-Online-Extractor/crea-exe.yml?branch=main&label=prove)](https://github.com/developerkenshi-coder/Media-Online-Extractor/actions/workflows/crea-exe.yml)
[![Licenza MIT](https://img.shields.io/badge/licenza-MIT-0F766E)](LICENSE)
[![Sostieni il progetto su Ko-fi](https://img.shields.io/badge/Ko--fi-sostieni_il_progetto-FF6433?logo=kofi&logoColor=white)](https://ko-fi.com/kenshi1299)

[Come iniziare](#come-iniziare) · [Cosa fa](#cosa-fa) · [Guide](#guide) · [Privacy](#password-e-privacy) · [Per chi sviluppa](#per-chi-sviluppa)

<img src="docs/schermata.png" width="820" alt="Due account iCloud in download insieme, con la percentuale nella nuvola">

</div>

## Come iniziare

1. **Scarica la versione per il tuo computer.** Non si installa.

| Versione | Per quali computer | File |
|---|---|---|
| **Windows** | Windows 10 e 11 a 64 bit | [exe](https://github.com/developerkenshi-coder/Media-Online-Extractor/releases/latest/download/Media.Online.Extractor.exe) |
| **Mac Apple Silicon** | Mac con chip M1 o successivo, da macOS 12 | [zip](https://github.com/developerkenshi-coder/Media-Online-Extractor/releases/latest/download/Media.Online.Extractor.Mac.Apple.Silicon.zip) |
| **Mac Intel** | Mac con processore Intel, da macOS 12 | [zip](https://github.com/developerkenshi-coder/Media-Online-Extractor/releases/latest/download/Media.Online.Extractor.Mac.Intel.zip) |

   Su Mac il tipo di chip è scritto in menu Apple > Informazioni su questo Mac.

2. **Aprilo.** Non ha una firma digitale a pagamento, quindi la prima volta il sistema chiede conferma:
   - **Windows:** "Ulteriori informazioni", poi "Esegui comunque".
   - **Mac:** apri lo zip e sposta l'app in Applicazioni. Aprila, chiudi l'avviso, poi vai in Impostazioni di Sistema > Privacy e sicurezza e premi "Apri comunque". Fino a macOS 14 basta un clic destro sull'app, poi "Apri".
3. **Scegli da dove prendere le foto:**

| | Che cosa serve | Quando conviene |
|---|---|---|
| **iCloud** | Email, password e codice a due fattori | Le foto sono su iCloud |
| **Google Foto** | Gli zip di [Google Takeout](https://takeout.google.com) | Le foto sono su Google, anche se non più sul telefono |
| **Telefono** | Il cavo USB, Android o iPhone | Le foto sono sul telefono: è la via più veloce |

> [!NOTE]
> Il programma copia soltanto: **non cancella e non modifica nulla** su iCloud, su Google Foto o sul telefono.

<div align="center">
<img src="docs/prima-pagina.png" width="410" alt="Prima pagina: email e scelta tra iCloud e Google Foto">
<img src="docs/telefono.png" width="410" alt="Importazione da un telefono Android completata">
<br>
<img src="docs/mac.png" width="820" alt="La versione per Mac durante un download da iCloud">
</div>

## Cosa fa

**Mette in ordine**
- Foto e video divisi in cartelle per anno e mese, con data e nome originali e senza doppioni.
- Cartelle separate per WhatsApp, Telegram, Instagram e altre app, dai telefoni Android.
- Data di scatto scritta nelle foto JPEG che non l'hanno; per Google anche posizione e descrizione. L'immagine non viene ricompressa.

**Scarica quello che vuoi**
- Totale di foto e video prima di partire, e un avviso se lo spazio sul disco sembra poco.
- Da iCloud: solo foto o solo video, un periodo, singoli album, librerie condivise.
- Fino a 20 account insieme, ognuno con la sua cartella.

**Lavora da solo**
- Stop e ripresa: i file già scaricati vengono saltati.
- Controllo delle foto nuove di iCloud, da ogni 30 minuti a ogni giorno, e importazione automatica delle nuove esportazioni di Google.
- Lavoro in background con un avviso quando un download finisce o serve il tuo intervento, e apertura all'accesso se la chiedi.
- Account e telefoni ricordati alla riapertura, con una casella per ognuno.

**È comodo da usare**
- Riconosce il servizio dall'email: Gmail è Google, per i domini aziendali guarda chi gestisce la posta, il resto è iCloud. La scelta si può correggere, perché un account Apple può usare un indirizzo Gmail.
- Italiano e inglese, tema chiaro e scuro, avviso quando esce una versione nuova.

## Guide

<details>
<summary><b>iCloud</b></summary>

Sull'iPhone, in Impostazioni > nome > iCloud, deve essere attivo "Accedi ai dati di iCloud sul web". Con la "Protezione avanzata dei dati" Apple chiede anche un consenso: il programma lo dice e tu lo approvi su iPhone, iPad o Mac. Scade dopo un po', quindi può servire di nuovo.

"Opzioni", nel riepilogo, sceglie tipo, periodo, album e librerie condivise. Una foto presente sia nella libreria sia in un album viene scaricata una volta sola.

</details>

<details>
<summary><b>Google Foto</b></summary>

Dal 2025 Google non permette più ai programmi di leggere tutta la libreria: l'unica via ufficiale e completa è Takeout.

1. Scrivi l'email e premi "Continua", poi "Apri Google Takeout". Accedi nel browser: è già selezionato solo Google Foto.
2. Scegli il formato `.zip` e la dimensione 50 GB. Google avvisa via email quando l'esportazione è pronta, dopo minuti o giorni.
3. Scarica tutti i file nella cartella Download. Il programma li trova da solo; con più account Google vanno scelti a mano.

Nella cartella di destinazione arrivano solo foto e video, ognuno controllato con l'impronta scritta nello zip. Se Google non dà la data, vale quella dentro la foto o il video. Quelli senza nessuna data finiscono in `Anno\Senza mese` o `Senza data`.

A importazione riuscita gli zip vanno nel Cestino. Restano dove sono se qualcosa non è stato importato, se manca una parte dell'esportazione o se contengono dati di altri servizi o file non riconosciuti.

Per le foto nuove serve un'altra esportazione: quelle già importate vengono saltate. Takeout può crearne una ogni due mesi per un anno: con "Importa da solo le nuove esportazioni", in "Opzioni", basta scaricarle. L'importazione parte quando i file sono fermi da 10 minuti.

Su Mac, Safari apre gli zip appena scaricati e lascia le cartelle "Takeout": il programma importa anche quelle.

</details>

<details>
<summary><b>Telefono Android o iPhone</b></summary>

È la via più veloce quando le foto sono sul telefono: niente accessi e niente attese di Google.

1. Premi "Importa dal telefono" e collega il telefono con il cavo, sbloccato.
2. Android: apri la notifica della connessione USB e scegli "Trasferimento di file" su Windows, "Trasferimento foto" o "PTP" su Mac. iPhone: tocca "Autorizza".
3. Il programma trova il telefono da solo e conta foto e video. Scegli la cartella e premi "Importa tutto".

Su Android legge `DCIM`, `Pictures`, `Movies`, `Download` e le immagini e i video di WhatsApp e Telegram, sulla memoria interna e sulla scheda; su iPhone tutto quello che il telefono mostra al computer. I file arrivano così come sono. Alla volta successiva copia solo quelli nuovi. Se il cavo si stacca, ricollegalo e premi "Riprendi".

Su Android le foto delle app vanno in cartelle a parte:

```text
Foto dal telefono
├── 2024\03                     fotocamera, schermate e tutto il resto
├── WhatsApp\Ricevute\2024\03
├── WhatsApp\Mandate\2024\03
├── Telegram\2024\03
└── Instagram\2024\03
```

Solo WhatsApp tiene separate le foto inviate. Su iPhone il computer non vede da quale app arriva una foto.

**Android su Mac:** il Mac legge Android solo in modalità "Trasferimento foto" (PTP). Alcuni telefoni così mostrano soltanto le foto della fotocamera, senza WhatsApp e le altre app: per quelle conviene la versione Windows.

Copia quello che è davvero sul telefono:

- le foto tolte con "Libera spazio" di Google Foto sono solo su Google: per quelle serve Takeout;
- con "Ottimizza spazio iPhone" gli originali possono stare solo su iCloud: per quelli aggiungi l'account iCloud;
- su Windows, un iPhone può convertire foto e video mentre li invia. Per avere gli originali, nelle impostazioni di Foto, in fondo, scegli "Mantieni originali". Un file arrivato incompleto o convertito viene segnalato e non salvato.

Le edizioni N di Windows hanno bisogno del Media Feature Pack.

</details>

<details>
<summary><b>Chiusura e background</b></summary>

**Windows.** La "X" chiede se tenere il programma in background o chiuderlo del tutto. In background i download continuano; un doppio clic sull'icona, o un nuovo avvio dell'exe, riapre la finestra. Con "Avvia con Windows", in "Impostazioni", il programma riparte da solo in background e continua i download interrotti degli account ricordati.

**Mac.** Il pulsante rosso chiude la finestra e il programma resta nel Dock, con la percentuale sull'icona: un clic la riapre. ⌘Q chiude del tutto, e chiede conferma se c'è un download in corso. "Apri all'accesso al Mac", in "Impostazioni", lo fa ripartire in background.

</details>

## Password e privacy

- **Password Apple:** va solo ad Apple e non viene salvata.
- **Password Google:** il programma non la chiede e non la vede. L'accesso avviene nel browser.
- **Telefono:** viene aperto in sola lettura.
- **Foto:** vanno solo nella cartella che scegli tu.

Usa il programma solo con il tuo account o con il consenso di chi ne è titolare.

<details>
<summary><b>Tutti i dettagli: che cosa resta sul computer e che cosa esce</b></summary>

- L'accesso a Google avviene solo nel browser: il programma non chiede e non vede la password.
- La password iCloud va solo ad Apple, tramite icloudpd. Non viene salvata, non compare sulla riga di comando e il programma la dimentica appena l'accesso è riuscito.
- Su Windows ogni motore è raggiungibile solo dal computer stesso (`127.0.0.N:8080`). La password parte solo dopo aver controllato che a rispondere sia proprio il motore. Quell'indirizzo però non è protetto da password: non usare il programma su un PC dove lavorano contemporaneamente persone di cui non ti fidi. Su Mac non c'è nessun indirizzo: programma e motore si parlano direttamente.
- Il telefono viene aperto in sola lettura, con le funzioni già presenti in Windows e in macOS. Le foto vanno solo nella cartella scelta.
- I dati del programma stanno in `%LOCALAPPDATA%\Media Online Extractor`, riservata al tuo utente Windows. Lì viene estratto anche icloudpd, controllato con la sua impronta a ogni avvio e cancellato alla chiusura. La sessione Apple viene cancellata quando esci dall'account o chiudi il programma.
- Con "Ricorda questo account" la sessione resta, cifrata per il tuo utente Windows, in `accountN.dat`; email, cartella e opzioni stanno in `account.json`. Di un telefono ricordato restano nome, identificativo e cartella. La sessione è in chiaro solo mentre icloudpd lavora, anche tra un controllo periodico e l'altro, perché la deve leggere. I programmi avviati dal tuo utente possono comunque decifrarla: non attivarlo su un PC condiviso. Quando Apple la fa scadere, il programma richiede la password.
- `registro.txt` contiene i messaggi dei download, con i nomi dei file; `importati.txt` l'elenco delle foto di Google e del telefono già importate. Si possono cancellare.
- **Su Mac** i dati stanno in `~/Library/Application Support/Media Online Extractor`, leggibile solo dal tuo utente. La sessione ricordata è cifrata con una chiave custodita nel Portachiavi. Dopo un aggiornamento il Mac può chiedere la password del Portachiavi per usarla: scegli "Consenti sempre". Se rifiuti, devi solo accedere di nuovo ad Apple.
- Per riconoscere un indirizzo aziendale il programma chiede al DNS chi gestisce la posta del dominio: parte solo il dominio, mai l'indirizzo.
- All'avvio, e poi una volta al giorno, chiede a GitHub qual è l'ultima versione. Non invia altro e non scarica nulla da solo.

</details>

## Per chi sviluppa

<details>
<summary><b>Creare il programma</b></summary>

**Windows**, senza installare nulla:

```powershell
powershell -ExecutionPolicy Bypass -File crea-exe.ps1
```

Lo script scarica icloudpd 1.37.1 dalla pagina ufficiale, ne controlla l'impronta SHA-256 e crea `uscita\Media Online Extractor.exe` con il compilatore già presente in Windows.

**Mac**, con Xcode o i suoi strumenti da riga di comando:

```bash
mac/crea-app.sh
```

Crea le due app, Apple Silicon e Intel, con il motore ufficiale controllato allo stesso modo. Restano separate perché la parte Intel non gira più sui Mac Apple Silicon da macOS 28.

GitHub Actions fa lo stesso a ogni push ed esegue le prove: i file si scaricano dalla scheda Actions. Con un tag come `v2.0.0` li pubblica anche nelle Releases.

</details>

<details>
<summary><b>Prove automatiche</b></summary>

**Windows.** Le prove guidano la finestra vera con un finto icloudpd, finte esportazioni di Takeout e telefoni finti, senza account veri. Vanno eseguite una alla volta, su un PC Windows con lo schermo attivo:

```powershell
powershell -ExecutionPolicy Bypass -File crea-exe.ps1 -Prova
powershell -ExecutionPolicy Bypass -File test\prova-flusso.ps1 C:\prove
powershell -ExecutionPolicy Bypass -File test\prova-multi.ps1 C:\prove
powershell -ExecutionPolicy Bypass -File test\prova-ricorda.ps1 C:\prove
powershell -ExecutionPolicy Bypass -File test\prova-takeout.ps1 C:\prove
powershell -ExecutionPolicy Bypass -File test\prova-telefono.ps1 C:\prove
powershell -ExecutionPolicy Bypass -File test\prova-opzioni.ps1 C:\prove
powershell -ExecutionPolicy Bypass -File test\prova-sicurezza.ps1 C:\prove
powershell -ExecutionPolicy Bypass -File test\prova-testi.ps1
```

`prova-flusso.ps1` accetta anche uno scenario: `adp`, `adpscade`, `falliti`, `pieno`, `caduta`, `ogniora`.

**Mac.** Motore, telefoni e servizi finti, senza finestra; circa mezzo minuto:

```bash
mac/prova.sh
```

`mac/crea-app.sh prova` crea l'app di prova, che usa solo dati finti.

</details>

<details>
<summary><b>Struttura del codice</b></summary>

| File | Contenuto |
|---|---|
| `src/Finestra.xaml`, `src/Finestra.cs` | Finestra ed elenco degli account |
| `src/Account.cs` | Accesso, conteggi e download di un account |
| `src/Motore.cs` | Avvio e controllo di icloudpd |
| `src/Importatore.cs` | Copia in `Anno\Mese` senza doppioni, comune a Takeout e telefono |
| `src/Takeout.cs`, `src/ArchivioZip.cs` | Importazione delle esportazioni di Google e lettura dei loro zip, anche oltre 4 GB |
| `src/Telefono.cs` | Lettura di Android e iPhone collegati con il cavo |
| `src/Metadati.cs` | Data, posizione e descrizione dentro foto e video |
| `src/Memoria.cs` | Account ricordati, impostazioni, sessioni cifrate |
| `src/Sistema.cs` | Dominio di posta, avvio con Windows, registro, versioni nuove |
| `src/Testi.cs`, `src/Tema.cs` | Testi in inglese, colori chiari e scuri |
| `src/Scena.cs` | Animazione della nuvola |
| `src/SceltaCartella.cs` | Finestra per scegliere la cartella |
| `mac/` | Versione per Mac, in Swift e SwiftUI, con la stessa divisione: `Account`, `Motore`, `Importatore`, `Takeout`, `Telefono`, `Metadati`, `Sistema`, `Viste`, `Scena`. Le traduzioni vengono da `src/Testi.cs` |

</details>

## Sostieni il progetto

Il programma è gratis. Se ti è utile, puoi offrire un caffè a chi lo sviluppa: **[ko-fi.com/kenshi1299](https://ko-fi.com/kenshi1299)**.

Hai trovato un problema? [Apri una segnalazione](https://github.com/developerkenshi-coder/Media-Online-Extractor/issues), senza password né dati personali.

## Licenza

[MIT](LICENSE). Per iCloud il programma contiene [icloudpd](https://github.com/icloud-photos-downloader/icloud_photos_downloader), anch'esso MIT: vedi [LICENZE-TERZE-PARTI.md](LICENZE-TERZE-PARTI.md).

Progetto indipendente, non realizzato, approvato o sponsorizzato da Apple o da Google. Apple e iCloud sono marchi di Apple Inc.; Google e Google Foto sono marchi di Google LLC.
