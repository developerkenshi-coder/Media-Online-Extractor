# Media Extractor for iCloud

Programma portable per Windows che scarica foto e video da iCloud, anche da più account insieme. È un'interfaccia grafica per [icloudpd](https://github.com/icloud-photos-downloader/icloud_photos_downloader), che fa tutto il lavoro con iCloud.

> Progetto indipendente, non realizzato, approvato o sponsorizzato da Apple. Apple e iCloud sono marchi di Apple Inc.

![Due account in download insieme](docs/schermata.png)

## Cosa fa

- Accesso con email, password e codice a due fattori, anche via SMS.
- Totale degli elementi, diviso in foto e video, prima di scaricare.
- Più account in parallelo, fino a 20, ognuno con la sua cartella.
- Foto e video ordinati in `Anno\Mese`.
- Avanzamento da 0 a 100%, con stop e ripresa: i file già scaricati vengono saltati.
- Controllo delle foto nuove ogni ora, se richiesto.

Non cancella e non modifica nulla su iCloud.

## Uso

Serve Windows 10 o 11 a 64 bit. Scarica `Media Extractor for iCloud.exe` dalle Releases e aprilo: non richiede installazione.

L'exe non ha una firma digitale. Se Windows mostra un avviso, scegli "Ulteriori informazioni", poi "Esegui comunque".

Sull'iPhone, in Impostazioni > nome > iCloud, deve essere attivo "Accedi ai dati di iCloud sul web" e spenta la "Protezione avanzata dei dati".

Usalo solo con il tuo account o con il consenso di chi ne è titolare.

## Password e privacy

- La password va solo ad Apple, tramite icloudpd. Non viene salvata e non compare sulla riga di comando.
- Ogni motore è raggiungibile solo dal computer stesso (`127.0.0.N:8080`). Quell'indirizzo non è protetto da password: non usare il programma su un PC dove lavorano contemporaneamente persone di cui non ti fidi.
- La sessione Apple sta in una cartella temporanea, cancellata quando esci dall'account o chiudi il programma.

## Creare l'exe

Su Windows, senza installare nulla:

```powershell
powershell -ExecutionPolicy Bypass -File crea-exe.ps1
```

Lo script scarica icloudpd 1.37.1 dalla pagina ufficiale, ne controlla l'impronta SHA-256 e crea `uscita\Media Extractor for iCloud.exe` con il compilatore già presente in Windows.

Da Mac o Linux non si può compilare. Ci pensa GitHub Actions: a ogni push crea l'exe, che si scarica dalla scheda Actions. Con un tag come `v1.1.0` lo pubblica anche nelle Releases.

## Prove

Le prove guidano la finestra vera con un finto icloudpd, senza account Apple. Vanno eseguite una alla volta, su un PC Windows con lo schermo attivo:

```powershell
powershell -ExecutionPolicy Bypass -File crea-exe.ps1 -Prova
powershell -ExecutionPolicy Bypass -File test\prova-flusso.ps1 C:\prove
powershell -ExecutionPolicy Bypass -File test\prova-multi.ps1 C:\prove
```

`prova-flusso.ps1` accetta anche uno scenario: `adp`, `falliti`, `pieno`, `caduta`, `ogniora`.

## Struttura

| File | Contenuto |
|---|---|
| `src/Finestra.xaml`, `src/Finestra.cs` | Finestra ed elenco degli account |
| `src/Account.cs` | Accesso, conteggi e download di un account |
| `src/Motore.cs` | Avvio e controllo di icloudpd |
| `src/Scena.cs` | Animazione della nuvola |
| `src/SceltaCartella.cs` | Finestra per scegliere la cartella |

## Licenza

[MIT](LICENSE). L'exe contiene icloudpd, anch'esso MIT: vedi [LICENZE-TERZE-PARTI.md](LICENZE-TERZE-PARTI.md).
