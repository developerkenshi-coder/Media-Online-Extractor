# Media Online Extractor

Programma portable per Windows che scarica foto e video da iCloud e da Google Foto, anche da più account insieme. Per iCloud usa [icloudpd](https://github.com/icloud-photos-downloader/icloud_photos_downloader); per Google Foto importa le esportazioni ufficiali di [Google Takeout](https://takeout.google.com).

> Progetto indipendente, non realizzato, approvato o sponsorizzato da Apple o da Google. Apple e iCloud sono marchi di Apple Inc.; Google e Google Foto sono marchi di Google LLC.

![Due account in download insieme](docs/schermata.png)

## Cosa fa

- Riconosce il servizio dall'email: Gmail è Google, il resto iCloud. La scelta si può correggere, perché un account Apple può usare un indirizzo Gmail.
- iCloud: accesso con email, password e codice a due fattori, anche via SMS.
- Google Foto: importa gli zip di Takeout con date e nomi originali, senza doppioni degli album.
- Totale degli elementi, diviso in foto e video, prima di scaricare.
- Più account in parallelo, fino a 20, ognuno con la sua cartella.
- Foto e video ordinati in `Anno\Mese`.
- Avanzamento da 0 a 100%, con stop e ripresa: i file già scaricati vengono saltati.
- Controllo delle foto nuove di iCloud ogni ora, se richiesto.
- Account ricordati alla riapertura, con una casella per ognuno.
- Lavoro in background, con l'icona vicino all'orologio.

Non cancella e non modifica nulla su iCloud o su Google Foto.

## Uso

Serve Windows 10 o 11 a 64 bit. Scarica `Media Online Extractor.exe` dalle Releases e aprilo: non richiede installazione.

L'exe non ha una firma digitale. Se Windows mostra un avviso, scegli "Ulteriori informazioni", poi "Esegui comunque".

### iCloud

Sull'iPhone, in Impostazioni > nome > iCloud, deve essere attivo "Accedi ai dati di iCloud sul web" e spenta la "Protezione avanzata dei dati".

### Google Foto

Dal 2025 Google non permette più ai programmi di leggere tutta la libreria: l'unica via ufficiale e completa è Takeout.

1. Scrivi l'email e premi "Continua", poi "Apri Google Takeout". Accedi nel browser: è già selezionato solo Google Foto.
2. Scegli il formato `.zip` e la dimensione 50 GB. Google avvisa via email quando l'esportazione è pronta, dopo minuti o giorni.
3. Scarica tutti i file nella cartella Download. Il programma li trova da solo; con più account Google vanno scelti a mano.

Nella cartella di destinazione arrivano solo foto e video. Le foto senza data di Google finiscono in `Anno\Senza mese` o `Senza data`.

A importazione riuscita gli zip vanno nel Cestino. Restano dove sono se qualcosa non è stato importato, se manca una parte dell'esportazione o se contengono dati di altri servizi o file non riconosciuti.

Per le foto nuove serve un'altra esportazione: quelle già importate vengono saltate.

### Chiusura e background

La "X" chiede se tenere il programma in background o chiuderlo del tutto. In background i download continuano; un doppio clic sull'icona, o un nuovo avvio dell'exe, riapre la finestra. Dopo un riavvio del PC il programma va riaperto a mano.

Usalo solo con il tuo account o con il consenso di chi ne è titolare.

## Password e privacy

- L'accesso a Google avviene solo nel browser: il programma non chiede e non vede la password.
- La password iCloud va solo ad Apple, tramite icloudpd. Non viene salvata e non compare sulla riga di comando.
- Ogni motore è raggiungibile solo dal computer stesso (`127.0.0.N:8080`). Quell'indirizzo non è protetto da password: non usare il programma su un PC dove lavorano contemporaneamente persone di cui non ti fidi.
- La sessione Apple sta in `%LOCALAPPDATA%\Media Online Extractor` e viene cancellata quando esci dall'account o chiudi il programma.
- Con "Ricorda questo account" la sessione resta, insieme a email e cartella scelta, in `account.json`. Chi può leggere i file del tuo utente Windows può usarla: non attivarlo su un PC condiviso. Quando Apple la fa scadere, il programma richiede la password.

## Creare l'exe

Su Windows, senza installare nulla:

```powershell
powershell -ExecutionPolicy Bypass -File crea-exe.ps1
```

Lo script scarica icloudpd 1.37.1 dalla pagina ufficiale, ne controlla l'impronta SHA-256 e crea `uscita\Media Online Extractor.exe` con il compilatore già presente in Windows.

Da Mac o Linux non si può compilare. Ci pensa GitHub Actions: a ogni push crea l'exe ed esegue le prove. L'exe si scarica dalla scheda Actions. Con un tag come `v2.0.0` lo pubblica anche nelle Releases.

## Prove

Le prove guidano la finestra vera con un finto icloudpd e finte esportazioni di Takeout, senza account veri. Vanno eseguite una alla volta, su un PC Windows con lo schermo attivo:

```powershell
powershell -ExecutionPolicy Bypass -File crea-exe.ps1 -Prova
powershell -ExecutionPolicy Bypass -File test\prova-flusso.ps1 C:\prove
powershell -ExecutionPolicy Bypass -File test\prova-multi.ps1 C:\prove
powershell -ExecutionPolicy Bypass -File test\prova-ricorda.ps1 C:\prove
powershell -ExecutionPolicy Bypass -File test\prova-takeout.ps1 C:\prove
```

`prova-flusso.ps1` accetta anche uno scenario: `adp`, `falliti`, `pieno`, `caduta`, `ogniora`.

## Struttura

| File | Contenuto |
|---|---|
| `src/Finestra.xaml`, `src/Finestra.cs` | Finestra ed elenco degli account |
| `src/Account.cs` | Accesso, conteggi e download di un account |
| `src/Motore.cs` | Avvio e controllo di icloudpd |
| `src/Takeout.cs` | Importazione delle esportazioni di Google |
| `src/Memoria.cs` | Account ricordati |
| `src/Scena.cs` | Animazione della nuvola |
| `src/SceltaCartella.cs` | Finestra per scegliere la cartella |

## Licenza

[MIT](LICENSE). L'exe contiene icloudpd, anch'esso MIT: vedi [LICENZE-TERZE-PARTI.md](LICENZE-TERZE-PARTI.md).
