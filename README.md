# Media Online Extractor

Programma portable per Windows che scarica foto e video da iCloud e da Google Foto, anche da più account insieme, e li copia da un telefono Android o da un iPhone collegato con il cavo. Per iCloud usa [icloudpd](https://github.com/icloud-photos-downloader/icloud_photos_downloader); per Google Foto importa le esportazioni ufficiali di [Google Takeout](https://takeout.google.com).

> Progetto indipendente, non realizzato, approvato o sponsorizzato da Apple o da Google. Apple e iCloud sono marchi di Apple Inc.; Google e Google Foto sono marchi di Google LLC.

![Due account in download insieme](docs/schermata.png)

## Cosa fa

- Riconosce il servizio dall'email: Gmail è Google, per i domini aziendali guarda chi gestisce la posta, il resto è iCloud. La scelta si può correggere, perché un account Apple può usare un indirizzo Gmail.
- iCloud: accesso con email, password e codice a due fattori, anche via SMS.
- Google Foto: importa gli zip di Takeout con date e nomi originali, senza doppioni degli album.
- Telefono Android o iPhone: un pulsante, il cavo USB e copia tutte le foto e i video che ci sono sopra.
- Totale degli elementi, diviso in foto e video, prima di scaricare.
- Più account in parallelo, fino a 20, ognuno con la sua cartella.
- Foto e video ordinati in `Anno\Mese`.
- Avanzamento da 0 a 100%, con stop e ripresa: i file già scaricati vengono saltati.
- iCloud: solo foto o solo video, un periodo, singoli album, librerie condivise.
- Controllo delle foto nuove di iCloud da ogni 30 minuti a ogni giorno; per Google, importazione automatica delle nuove esportazioni.
- Data di scatto scritta nelle foto JPEG che non l'hanno; per Google anche posizione e descrizione. L'immagine non viene ricompressa.
- Avviso prima di partire se lo spazio sul disco sembra poco.
- Account ricordati alla riapertura, con una casella per ognuno.
- Lavoro in background, con l'icona vicino all'orologio e un avviso quando un download finisce o serve il tuo intervento.
- Avvio con Windows, se richiesto, con ripresa dei download interrotti.
- Italiano e inglese, tema chiaro e scuro, avviso quando esce una versione nuova.

Non cancella e non modifica nulla su iCloud, su Google Foto o sul telefono.

## Uso

Serve Windows 10 o 11 a 64 bit. Scarica `Media Online Extractor.exe` dalle Releases e aprilo: non richiede installazione.

L'exe non ha una firma digitale. Se Windows mostra un avviso, scegli "Ulteriori informazioni", poi "Esegui comunque".

### iCloud

Sull'iPhone, in Impostazioni > nome > iCloud, deve essere attivo "Accedi ai dati di iCloud sul web". Con la "Protezione avanzata dei dati" Apple chiede anche un consenso: il programma lo dice e tu lo approvi su iPhone, iPad o Mac. Scade dopo un po', quindi può servire di nuovo.

"Opzioni", nel riepilogo, sceglie tipo, periodo, album e librerie condivise. Una foto presente sia nella libreria sia in un album viene scaricata una volta sola.

### Google Foto

Dal 2025 Google non permette più ai programmi di leggere tutta la libreria: l'unica via ufficiale e completa è Takeout.

1. Scrivi l'email e premi "Continua", poi "Apri Google Takeout". Accedi nel browser: è già selezionato solo Google Foto.
2. Scegli il formato `.zip` e la dimensione 50 GB. Google avvisa via email quando l'esportazione è pronta, dopo minuti o giorni.
3. Scarica tutti i file nella cartella Download. Il programma li trova da solo; con più account Google vanno scelti a mano.

Nella cartella di destinazione arrivano solo foto e video, ognuno controllato con l'impronta scritta nello zip. Se Google non dà la data, vale quella dentro la foto o il video. Quelli senza nessuna data finiscono in `Anno\Senza mese` o `Senza data`.

A importazione riuscita gli zip vanno nel Cestino. Restano dove sono se qualcosa non è stato importato, se manca una parte dell'esportazione o se contengono dati di altri servizi o file non riconosciuti.

Per le foto nuove serve un'altra esportazione: quelle già importate vengono saltate. Takeout può crearne una ogni due mesi per un anno: con "Importa da solo le nuove esportazioni", in "Opzioni", basta scaricarle. L'importazione parte quando i file sono fermi da 10 minuti.

### Telefono

È la via più veloce quando le foto sono sul telefono: niente accessi e niente attese di Google.

1. Premi "Importa dal telefono" e collega il telefono con il cavo, sbloccato.
2. Android: apri la notifica della connessione USB e scegli "Trasferimento di file". iPhone: tocca "Autorizza".
3. Il programma trova il telefono da solo e conta foto e video. Scegli la cartella e premi "Importa tutto".

Su Android legge `DCIM`, `Pictures`, `Movies`, `Download` e le immagini e i video di WhatsApp e Telegram, sulla memoria interna e sulla scheda; su iPhone tutto quello che il telefono mostra a Windows. I file arrivano così come sono. Le foto delle app vanno in cartelle a parte, sempre divise per anno e mese: `WhatsApp\Ricevute`, `WhatsApp\Mandate`, `Telegram`, `Instagram` e così via. Solo WhatsApp tiene separate quelle inviate, e su iPhone Windows non vede da quale app arriva una foto. Alla volta successiva copia solo quelli nuovi. Se il cavo si stacca, ricollegalo e premi "Riprendi".

Copia quello che è davvero sul telefono:

- le foto tolte con "Libera spazio" di Google Foto sono solo su Google: per quelle serve Takeout;
- con "Ottimizza spazio iPhone" gli originali possono stare solo su iCloud: per quelli aggiungi l'account iCloud;
- un iPhone può convertire foto e video mentre li invia. Per avere gli originali, nelle impostazioni di Foto, in fondo, scegli "Mantieni originali". Un file arrivato incompleto o convertito viene segnalato e non salvato.

Le edizioni N di Windows hanno bisogno del Media Feature Pack.

### Chiusura e background

La "X" chiede se tenere il programma in background o chiuderlo del tutto. In background i download continuano; un doppio clic sull'icona, o un nuovo avvio dell'exe, riapre la finestra. Con "Avvia con Windows", in "Impostazioni", il programma riparte da solo in background e continua i download interrotti degli account ricordati.

Usalo solo con il tuo account o con il consenso di chi ne è titolare.

## Password e privacy

- L'accesso a Google avviene solo nel browser: il programma non chiede e non vede la password.
- La password iCloud va solo ad Apple, tramite icloudpd. Non viene salvata, non compare sulla riga di comando e il programma la dimentica appena l'accesso è riuscito.
- Ogni motore è raggiungibile solo dal computer stesso (`127.0.0.N:8080`). La password parte solo dopo aver controllato che a rispondere sia proprio il motore. Quell'indirizzo però non è protetto da password: non usare il programma su un PC dove lavorano contemporaneamente persone di cui non ti fidi.
- Il telefono viene aperto in sola lettura, con le funzioni già presenti in Windows. Le foto vanno solo nella cartella scelta.
- I dati del programma stanno in `%LOCALAPPDATA%\Media Online Extractor`, riservata al tuo utente Windows. Lì viene estratto anche icloudpd, controllato con la sua impronta a ogni avvio e cancellato alla chiusura. La sessione Apple viene cancellata quando esci dall'account o chiudi il programma.
- Con "Ricorda questo account" la sessione resta, cifrata per il tuo utente Windows, in `accountN.dat`; email, cartella e opzioni stanno in `account.json`. Di un telefono ricordato restano nome, identificativo e cartella. La sessione è in chiaro solo mentre icloudpd lavora, anche tra un controllo periodico e l'altro, perché la deve leggere. I programmi avviati dal tuo utente possono comunque decifrarla: non attivarlo su un PC condiviso. Quando Apple la fa scadere, il programma richiede la password.
- `registro.txt` contiene i messaggi dei download, con i nomi dei file; `importati.txt` l'elenco delle foto di Google e del telefono già importate. Si possono cancellare.
- Per riconoscere un indirizzo aziendale il programma chiede al DNS chi gestisce la posta del dominio: parte solo il dominio, mai l'indirizzo.
- All'avvio, e poi una volta al giorno, chiede a GitHub qual è l'ultima versione. Non invia altro e non scarica nulla da solo.

## Creare l'exe

Su Windows, senza installare nulla:

```powershell
powershell -ExecutionPolicy Bypass -File crea-exe.ps1
```

Lo script scarica icloudpd 1.37.1 dalla pagina ufficiale, ne controlla l'impronta SHA-256 e crea `uscita\Media Online Extractor.exe` con il compilatore già presente in Windows.

Da Mac o Linux non si può compilare. Ci pensa GitHub Actions: a ogni push crea l'exe ed esegue le prove. L'exe si scarica dalla scheda Actions. Con un tag come `v2.0.0` lo pubblica anche nelle Releases.

## Prove

Le prove guidano la finestra vera con un finto icloudpd, finte esportazioni di Takeout e telefoni finti, senza account veri. Vanno eseguite una alla volta, su un PC Windows con lo schermo attivo:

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

## Struttura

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

## Licenza

[MIT](LICENSE). L'exe contiene icloudpd, anch'esso MIT: vedi [LICENZE-TERZE-PARTI.md](LICENZE-TERZE-PARTI.md).
