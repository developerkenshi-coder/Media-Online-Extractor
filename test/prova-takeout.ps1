# Google Foto: esportazioni finte di Takeout, importate dalla finestra vera.
param([string]$Lavoro)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\guida.ps1"
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem, System.Drawing
$script:foto = Join-Path $Lavoro 'foto-takeout'
$download = Join-Path $Lavoro 'download'
$dest = Join-Path $Lavoro 'google à €'
foreach ($d in $download, $dest) { if (Test-Path $d) { Remove-Item -Recurse -Force $d } }
New-Item -ItemType Directory -Force $script:foto, $download | Out-Null
$env:FINTO_DOWNLOAD = $download
$env:FINTO_ATTESA = '2'
$env:FINTO_FOTO = Join-Path $Lavoro 'richiesta-foto.txt'
$radice = 'Takeout/Google Foto'
$anno = "$radice/Foto da 2024"

function New-Zip($nome, $voci) {
    $z = [IO.Compression.ZipFile]::Open("$download\$nome.tmp", 'Create')
    foreach ($v in $voci.GetEnumerator()) {
        $s = $z.CreateEntry($v.Key).Open()
        $b = if ($v.Value -is [byte[]]) { $v.Value } else { [Text.Encoding]::UTF8.GetBytes($v.Value) }; $s.Write($b, 0, $b.Length); $s.Close()
    }
    $z.Dispose()
    Move-Item "$download\$nome.tmp" "$download\$nome" # come il browser: il nome vero arriva alla fine
}
# riscrive l'indice come fa Google oltre i 4 GB: valori in zip64 e, in più, il numero del disco (28 byte)
function Convert-Zip64($nome) {
    $b = [IO.File]::ReadAllBytes("$download\$nome"); $f = $b.Length - 22
    $quante = [BitConverter]::ToUInt16($b, $f + 10); $p = $inizio = [BitConverter]::ToUInt32($b, $f + 16)
    $m = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter $m; $w.Write($b, 0, $inizio)
    $pieno = [uint32]::MaxValue
    foreach ($n in 1..$quante) {
        $l = [BitConverter]::ToUInt16($b, $p + 28)
        $w.Write($b, $p, 20); $w.Write($pieno); $w.Write($pieno); $w.Write([uint16]$l); $w.Write([uint16]32); $w.Write($b, $p + 32, 10); $w.Write($pieno); $w.Write($b, $p + 46, $l)
        $w.Write([uint16]1); $w.Write([uint16]28)
        $w.Write([uint64][BitConverter]::ToUInt32($b, $p + 24)); $w.Write([uint64][BitConverter]::ToUInt32($b, $p + 20)); $w.Write([uint64][BitConverter]::ToUInt32($b, $p + 42)); $w.Write([uint32]0)
        $p += 46 + $l + [BitConverter]::ToUInt16($b, $p + 30)
    }
    $fine = [uint64]$m.Position
    $w.Write([uint32]0x06064b50); $w.Write([uint64]44); $w.Write([uint16]45); $w.Write([uint16]45); $w.Write([uint64]0); $w.Write([uint64]$quante); $w.Write([uint64]$quante); $w.Write($fine - $inizio); $w.Write([uint64]$inizio)
    $w.Write([uint32]0x07064b50); $w.Write([uint32]0); $w.Write($fine); $w.Write([uint32]1)
    $w.Write([uint32]0x06054b50); $w.Write([uint32]0); $w.Write([uint16]::MaxValue); $w.Write([uint16]::MaxValue); $w.Write($pieno); $w.Write($pieno); $w.Write([uint16]0)
    [IO.File]::WriteAllBytes("$download\$nome", $m.ToArray())
}
function Json($titolo, $mese) {
    $t = [DateTimeOffset]::new(2024, $mese, 15, 12, 0, 0, [TimeSpan]::Zero).ToUnixTimeSeconds()
    '{"title":"' + $titolo + '","photoTakenTime":{"timestamp":"' + $t + '","formatted":"x"}}'
}
# JPEG vero; con una data, la porta già scritta dentro
function New-Jpeg($colore, $data) {
    $b = New-Object Drawing.Bitmap 64, 48
    $g = [Drawing.Graphics]::FromImage($b); $g.Clear($colore); $g.Dispose()
    if ($data) {
        $p = [Runtime.Serialization.FormatterServices]::GetUninitializedObject([Drawing.Imaging.PropertyItem])
        $p.Id = 0x9003; $p.Type = 2; $p.Value = [Text.Encoding]::ASCII.GetBytes("$data`0"); $p.Len = $p.Value.Length
        $b.SetPropertyItem($p)
    }
    $m = New-Object IO.MemoryStream; $b.Save($m, [Drawing.Imaging.ImageFormat]::Jpeg); $b.Dispose()
    , $m.ToArray()
}
function Get-Exif($file, $id) {
    $i = [Drawing.Image]::FromFile($file)
    try { if ($i.PropertyIdList -contains $id) { , $i.GetPropertyItem($id).Value } } finally { $i.Dispose() }
}
function New-Esportazione {
    $lungo = 'Screenshot_20240115-101010_Una app con nome lungo.jpg'
    New-Zip 'takeout-20260101T101010Z-001.zip' ([ordered]@{
        'Takeout/archive_browser.html' = '<html>'
        "$anno/IMG_0001.jpg" = 'uno'
        "$anno/IMG_0001-modificato.jpg" = 'uno modificata'
        "$anno/IMG_0002.jpg" = 'due'
        "$anno/IMG_0002.jpg.supplemental-metadata.json" = (Json 'IMG_0002.jpg' 6)
        "$anno/IMG_0002(1).jpg" = 'due diversa'
        "$anno/IMG_0002.jpg.supplemental-metadata(1).json" = (Json 'IMG_0002.jpg' 6)
        "$anno/$lungo" = 'lungo'
        "$anno/$($lungo.Substring(0, 46)).json" = (Json $lungo 1)
        "$anno/video.mp4" = 'video'
        "$anno/video.mp4.supplemental-metadata.json" = (Json 'video.mp4' 7)
        "$anno/IMG_0003.HEIC" = 'live'
        "$anno/IMG_0003.HEIC.supplemental-meta.json" = (Json 'IMG_0003.HEIC' 8)
        "$anno/IMG_0003.MP4" = 'live video'
        "$anno/orfana.png" = 'orfana'
        "$radice/Vacanze/metadati.json" = '{"title":"Vacanze"}'
        "$radice/Vacanze/IMG_0002.jpg" = 'due'
        "$radice/Vacanze/../../../fuori.jpg" = 'fuori'
    })
    New-Zip 'takeout-20260101T101010Z-002.zip' ([ordered]@{ "$anno/IMG_0001.jpg.supplemental-metadata.json" = (Json 'IMG_0001.jpg' 5) })
}
$attesi = '2024\01\Screenshot_20240115-101010_Una app con nome lungo.jpg', '2024\05\IMG_0001-modificato.jpg', '2024\05\IMG_0001.jpg',
    '2024\06\IMG_0002 (2).jpg', '2024\06\IMG_0002.jpg', '2024\07\video.mp4', '2024\08\IMG_0003.HEIC', '2024\08\IMG_0003.MP4',
    '2024\Senza mese\orfana.png', 'Senza data\fuori.jpg'
function Get-File { (Get-ChildItem $dest -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($dest.Length + 1) } | Sort-Object) -join '|' }
function Get-Zip { (Get-ChildItem $download | ForEach-Object Name | Sort-Object) -join ', ' }
function Use-Zip($quanti) {
    Wait-Per { (Get-Testo ExportFound) -like "$quanti file: *" }
    Invoke-El UseZips
    Wait-Per { (Get-Testo CountTotal) -match '^\d' }
}
function Import-Zip($titolo = 'Tutto scaricato') {
    Invoke-El StartButton
    Wait-Per { (Get-Testo ProgressTitle) -eq $titolo -and (Get-Testo ProgressNote) -match 'zip' } 90
}

Start-Prova (Join-Path $PSScriptRoot '..\uscita\prova.exe')
try {
    Set-Testo Email 'mario@example.com'
    Assert-Uguale 'example.com, campo password' ([bool](Get-El Password)) 'True'
    Set-Testo Email 'mario@gmail.com'
    Assert-Uguale 'gmail.com, campo password' ([bool](Get-El Password)) 'False'
    Save-Foto 'g1-accesso'
    Assert-Uguale 'logo Ko-fi, suggerimento' (Get-El KofiButton).Current.HelpText 'Sostieni il progetto!'
    Add-Type -AssemblyName System.Windows.Forms
    $script:win.SetFocus(); $q = (Get-El KofiButton).Current.BoundingRectangle
    [Windows.Forms.Cursor]::Position = New-Object Drawing.Point ([int]($q.X + 5)), ([int]($q.Y + 5)); Start-Sleep -Milliseconds 300
    [Windows.Forms.Cursor]::Position = New-Object Drawing.Point ([int]($q.X + $q.Width / 2)), ([int]($q.Y + $q.Height / 2)); Start-Sleep 1
    $f = $script:win.Current.BoundingRectangle; $schermo = New-Object Drawing.Bitmap ([int]$f.Width), ([int]$f.Height)
    $g = [Drawing.Graphics]::FromImage($schermo); $g.CopyFromScreen([int]$f.X, [int]$f.Y, 0, 0, $schermo.Size); $g.Dispose()
    $schermo.Save((Join-Path $script:foto 'g1b-kofi.png')); $schermo.Dispose()
    Select-El ServiceICloud
    Assert-Uguale 'gmail.com usato con Apple, campo password' ([bool](Get-El Password)) 'True'
    Select-El ServiceGoogle
    Invoke-El LoginButton
    Wait-Per { Get-El ExportFound }

    # --- esportazione in due parti
    New-Esportazione
    Use-Zip 2
    Assert-Uguale 'conteggi' "$(Get-Testo CountTotal) / $(Get-Testo CountPhotos) / $(Get-Testo CountVideos)" '11 / 9 / 2'
    Set-Testo Destination $dest
    Start-Sleep -Milliseconds 300; Save-Foto 'g2-riepilogo'
    Import-Zip
    Start-Sleep 1; Save-Foto 'g3-fine'
    Assert-Uguale 'file importati' (Get-File) (($attesi | Sort-Object) -join '|')
    Assert-Uguale 'data del file' (Get-Item "$dest\2024\05\IMG_0001.jpg").LastWriteTimeUtc.ToString('yyyy-MM-dd HH:mm') '2024-05-15 12:00'
    Assert-Uguale 'contenuti dei due omonimi' "$(Get-Content "$dest\2024\06\IMG_0002.jpg"), $(Get-Content "$dest\2024\06\IMG_0002 (2).jpg")" 'due, due diversa'
    Assert-Uguale 'zip rimasti' (Get-Zip) ''
    $cestino = (New-Object -ComObject Shell.Application).Namespace(10).Items() | ForEach-Object Name
    Assert-Uguale 'zip nel Cestino' @($cestino -like 'takeout-20260101T101010Z-00*').Count '2'

    # --- stessa esportazione: nessun doppione
    New-Esportazione
    Invoke-El SideAction; Use-Zip 2; Import-Zip
    Assert-Uguale 'seconda importazione' (Get-Testo ProgressSaved) 'File salvati ora: 0'
    Assert-Uguale 'file dopo la seconda importazione' (Get-File) (($attesi | Sort-Object) -join '|')
    Remove-Item "$dest\2024\07\video.mp4"
    New-Esportazione
    Invoke-El SideAction; Use-Zip 2; Import-Zip
    Assert-Uguale 'torna solo il file cancellato' (Get-Testo ProgressSaved) 'File salvati ora: 1'
    Assert-Uguale 'file dopo la terza importazione' (Get-File) (($attesi | Sort-Object) -join '|')

    # --- dati di Google dentro i JPEG, data letta dalla foto, cartella con un nome qualunque
    $nuda = New-Jpeg 'Teal'
    $json = '{"title":"nuda.jpg","description":"Gita à mare","photoTakenTime":{"timestamp":"1710504000"},"geoData":{"latitude":-45.5,"longitude":9.25,"altitude":120.0}}'
    New-Zip 'takeout-20260110T101010Z-001.zip' ([ordered]@{
        'Takeout/Bilder/Bilder von 2024/nuda.jpg' = $nuda
        'Takeout/Bilder/Bilder von 2024/nuda.jpg.supplemental-metadata.json' = $json
        'Takeout/Bilder/Bilder von 2024/datata.jpg' = (New-Jpeg 'Orange' '2022:03:04 05:06:07')
    })
    Invoke-El SideAction; Use-Zip 1; Import-Zip
    $f = "$dest\2024\03\nuda.jpg"
    Assert-Uguale 'data scritta' ([Text.Encoding]::ASCII.GetString((Get-Exif $f 0x9003)).TrimEnd([char]0)) ([DateTimeOffset]::FromUnixTimeSeconds(1710504000).LocalDateTime.ToString('yyyy:MM:dd HH:mm:ss'))
    Assert-Uguale 'descrizione scritta' ([Text.Encoding]::UTF8.GetString((Get-Exif $f 0x010E)).TrimEnd([char]0)) 'Gita à mare'
    Assert-Uguale 'latitudine' "$([Text.Encoding]::ASCII.GetString((Get-Exif $f 1)).TrimEnd([char]0)) $([BitConverter]::ToUInt32((Get-Exif $f 2), 0) / [BitConverter]::ToUInt32((Get-Exif $f 2), 4))" 'S 45'
    Assert-Uguale 'longitudine' "$([Text.Encoding]::ASCII.GetString((Get-Exif $f 3)).TrimEnd([char]0)) $([BitConverter]::ToUInt32((Get-Exif $f 4), 0) / [BitConverter]::ToUInt32((Get-Exif $f 4), 4))" 'E 9'
    $dopo = [IO.File]::ReadAllBytes($f); $coda = [Math]::Min(300, $nuda.Length)
    Assert-Uguale 'immagine intatta' ([Convert]::ToBase64String($dopo, $dopo.Length - $coda, $coda)) ([Convert]::ToBase64String($nuda, $nuda.Length - $coda, $coda))
    Assert-Uguale 'data letta dalla foto' (Test-Path "$dest\2022\03\datata.jpg") 'True'
    Remove-Item (Join-Path $env:LOCALAPPDATA 'Media Online Extractor Prova\importati.txt') # anche senza indice, la foto completata si riconosce
    New-Zip 'takeout-20260110T101010Z-001.zip' ([ordered]@{ 'Takeout/Bilder/Bilder von 2024/nuda.jpg' = $nuda; 'Takeout/Bilder/Bilder von 2024/nuda.jpg.supplemental-metadata.json' = $json })
    Invoke-El SideAction; Use-Zip 1; Import-Zip
    Assert-Uguale 'foto completata, di nuovo' (Get-Testo ProgressSaved) 'File salvati ora: 0'

    # --- le foto da completare si scrivono una volta sola: sui dischi lenti è il grosso del tempo
    $r = New-Object Random 1; $pesanti = [ordered]@{}
    foreach ($i in 1..6) {
        $testa = New-Jpeg 'Teal'; $jpeg = New-Object byte[] (10MB); $r.NextBytes($jpeg); $testa.CopyTo($jpeg, 0)
        $pesanti["$anno/pesante$i.jpg"] = $jpeg; $pesanti["$anno/pesante$i.jpg.supplemental-metadata.json"] = (Json "pesante$i.jpg" 2)
    }
    New-Zip 'takeout-20260112T101010Z-001.zip' $pesanti
    Invoke-El SideAction; Use-Zip 1
    $prima = (Get-CimInstance Win32_Process -Filter "ProcessId=$($script:proc.Id)").WriteTransferCount
    Import-Zip
    $scritti = ((Get-CimInstance Win32_Process -Filter "ProcessId=$($script:proc.Id)").WriteTransferCount - $prima) / 60MB
    "scritture -> $([Math]::Round($scritti, 2)) volte il peso delle foto"
    Assert-Uguale 'foto pesante completata' ([Text.Encoding]::ASCII.GetString((Get-Exif "$dest\2024\02\pesante6.jpg" 0x9003)).Substring(0, 10)) '2024:02:15'
    Assert-Uguale 'foto scritte una volta sola' ($scritti -lt 1.2) 'True'

    # --- zip grandi di Google: prima arriva solo la seconda parte, senza le date, poi tutte e due
    $film = [byte[]]((0, 0, 0, 24) + [Text.Encoding]::ASCII.GetBytes('ftypisom resto del video')); $mov = [byte[]]((0, 0, 0, 20) + [Text.Encoding]::ASCII.GetBytes('ftypqt  resto'))
    $due = [ordered]@{ "$anno/tardi.jpg" = 'tardi'; "$anno/PXL_1.RAW-01.MP.COVER" = $film }
    New-Zip 'takeout-20260115T101010Z-002.zip' $due
    Invoke-El SideAction; Use-Zip 1; Import-Zip
    Assert-Uguale 'senza la prima parte' "$(Test-Path "$dest\2024\Senza mese\tardi.jpg"), $(Test-Path "$dest\2024\Senza mese\PXL_1.RAW-01.MP.COVER.mp4")" 'True, True'
    New-Zip 'takeout-20260115T101010Z-001.zip' ([ordered]@{
        "$anno/tardi.jpg.supplemental-metadata.json" = (Json 'tardi.jpg' 10); "$anno/PXL_1.RAW-01.MP.COVER.jpg.supplemental-metadata.json" = (Json 'PXL_1.RAW-01.MP.COVER.jpg' 10)
        "$anno/IMG_7_MP" = $mov; "$anno/IMG_8_MP" = [byte[]]((0, 0, 0, 8) + [Text.Encoding]::ASCII.GetBytes('wide resto')); "$anno/PXL_2.MP" = $film; "$anno/PXL_2.MP.jpg" = 'foto mossa'; "$anno/PXL_2.MP.jpg.supplemental-metadata.json" = (Json 'PXL_2.MP.jpg' 11)
        "$anno/grande à.jpg" = 'grande' * 500; "$anno/grande à.jpg.supplemental-metadata.json" = (Json 'grande à.jpg' 12)
    })
    Convert-Zip64 'takeout-20260115T101010Z-001.zip'
    $letto = [IO.Compression.ZipFile]::OpenRead("$download\takeout-20260115T101010Z-001.zip")
    try { $letto.Entries[0].Open().Dispose(); $net = 'letto' } catch { $net = 'non letto' } finally { $letto.Dispose() }
    Assert-Uguale 'lo zip riproduce il difetto di .NET' $net 'non letto'
    Invoke-El SideAction; Use-Zip 2
    Assert-Uguale 'zip64, conteggi' "$(Get-Testo CountTotal) / $(Get-Testo CountPhotos) / $(Get-Testo CountVideos)" '7 / 3 / 4'
    Import-Zip
    Assert-Uguale 'zip64, salvati' (Get-Testo ProgressSaved) 'File salvati ora: 7'
    Assert-Uguale 'zip64, file' ((Get-ChildItem "$dest\2024\1[012]\*", "$dest\2024\Senza mese" -File | Where-Object Name -ne 'orfana.png' | ForEach-Object { $_.FullName.Substring($dest.Length + 6) } | Sort-Object) -join '|') '10\PXL_1.RAW-01.MP.COVER.mp4|10\tardi.jpg|11\PXL_2.MP.jpg|11\PXL_2.MP.mp4|12\grande à.jpg|Senza mese\IMG_7_MP.mov|Senza mese\IMG_8_MP.mov'
    Assert-Uguale 'zip64, contenuto' ([IO.File]::ReadAllText("$dest\2024\12\grande à.jpg") -ceq ('grande' * 500)) 'True'
    Assert-Uguale 'zip64, zip rimasti' (Get-Zip) ''

    # --- zip da conservare
    New-Zip 'takeout-20260202T101010Z-001.zip' ([ordered]@{ "$anno/a.jpg" = 'a'; 'Takeout/Drive/documento.docx' = 'x' })
    New-Zip 'takeout-20260203T101010Z-001.zip' ([ordered]@{ "$anno/b.jpg" = 'b'; "$anno/c.xyz" = 'x' })
    New-Zip 'takeout-20260204T101010Z-001.zip' ([ordered]@{ "$anno/d.jpg" = 'd' })
    Invoke-El SideAction; Use-Zip 3
    Assert-Uguale 'nota' (Get-Testo SummaryNote) 'Alla fine restano solo foto e video: i file zip importati vanno nel Cestino. Restano quelli che contengono anche dati di altri servizi Google. Restano quelli con file che non riconosco come foto o video.'
    Save-Foto 'g4-zip-conservati'
    Import-Zip
    Assert-Uguale 'zip con altri dati' (Get-Zip) 'takeout-20260202T101010Z-001.zip, takeout-20260203T101010Z-001.zip'
    Remove-Item "$download\*"
    New-Zip 'takeout-20260205T101010Z-002.zip' ([ordered]@{ "$anno/e.jpg" = 'e' })
    Invoke-El SideAction; Use-Zip 1
    "nota -> $(Get-Testo SummaryNote)"
    Import-Zip
    Assert-Uguale 'zip senza la prima parte' (Get-Zip) 'takeout-20260205T101010Z-002.zip'
    Remove-Item "$download\*"

    # --- file incompleto
    [IO.File]::WriteAllText("$download\takeout-20260206T101010Z-001.zip", 'troncato')
    Invoke-El SideAction; Wait-Per { (Get-Testo ExportFound) -like '1 file: *' }; Invoke-El UseZips
    Wait-Per { (Get-El ExportError) -and (Get-Testo ExportError) }
    Assert-Uguale 'zip troncato' (Get-Testo ExportError) 'Il file takeout-20260206T101010Z-001.zip è incompleto o danneggiato. Scaricalo di nuovo.'
    Remove-Item "$download\*"; Wait-Per { (Get-Testo ExportFound) -like 'Nessuno*' }

    # --- una foto illeggibile: le altre si salvano, lo zip resta
    $z = "$download\takeout-20260207T101010Z-001.zip"
    New-Zip 'takeout-20260207T101010Z-001.zip' ([ordered]@{
        "$anno/rotta.jpg" = 'contenuto'; "$anno/gonfia.jpg" = 'g' * 5MB; "$anno/sana.jpg" = 'sana'; "$anno/prolissa.jpg" = 'prolissa'
        "$anno/prolissa.jpg.supplemental-metadata.json" = (Json 'prolissa.jpg' 9).Insert(1, '"x":"' + 'x' * 1.5MB + '",')
    })
    # un solo byte cambiato nell'impronta attesa: lo zip si apre e si estrae, ma il contenuto non corrisponde
    $b = [IO.File]::ReadAllBytes($z); $fine = [Text.Encoding]::GetEncoding(28591).GetString($b).IndexOf("PK$([char]1)$([char]2)"); $b[$fine + 16] = $b[$fine + 16] -bxor 1
    # il secondo file dichiara 100 byte ed è di 5 MB
    $fine = [Text.Encoding]::GetEncoding(28591).GetString($b).IndexOf("PK$([char]1)$([char]2)", $fine + 4); [BitConverter]::GetBytes(100).CopyTo($b, $fine + 24); [IO.File]::WriteAllBytes($z, $b)
    Use-Zip 1; Import-Zip 'Mancano alcuni file'
    "nota -> $(Get-Testo ProgressNote)"
    Assert-Uguale 'zip con errori' (Get-Zip) 'takeout-20260207T101010Z-001.zip'
    Assert-Uguale 'foto sana' (Test-Path "$dest\2024\Senza mese\sana.jpg") 'True'
    Assert-Uguale 'foto rotta' (Test-Path "$dest\2024\Senza mese\rotta.jpg*") 'False'
    Assert-Uguale 'file gonfiato' "$(Test-Path "$dest\2024\Senza mese\gonfia.jpg*"), $([bool](Select-String (Join-Path $env:LOCALAPPDATA 'Media Online Extractor Prova\registro.txt') -Pattern 'gonfia.jpg: il file nello zip è più grande' -Encoding UTF8 -Quiet))" 'False, True'
    Assert-Uguale 'JSON enorme ignorato' (Test-Path "$dest\2024\Senza mese\prolissa.jpg") 'True'
    Invoke-El SideAction; Invoke-El ChangeZips
    Remove-Item "$download\*"; Wait-Per { (Get-Testo ExportFound) -like 'Nessuno*' }

    # --- fermata e ripresa su un video grande
    $grande = [IO.Compression.ZipFile]::Open("$download\grande.tmp", 'Create')
    $s = $grande.CreateEntry("$anno/grande.mp4", 'Fastest').Open(); $m = New-Object byte[] (1MB)
    foreach ($i in 1..3000) { $s.Write($m, 0, $m.Length) }
    $s.Close(); $grande.Dispose()
    Move-Item "$download\grande.tmp" "$download\takeout-20260208T101010Z-001.zip"
    Use-Zip 1; Invoke-El StartButton
    Wait-Per { Get-ChildItem $dest -Recurse -Filter '*.takeout-part' } 10
    Invoke-El SideAction
    Wait-Per { (Get-Testo ProgressTitle) -eq 'Download fermato' }
    Assert-Uguale 'parziali dopo lo stop' @(Get-ChildItem $dest -Recurse -Filter '*.takeout-part').Count '0'
    Assert-Uguale 'zip dopo lo stop' (Get-Zip) 'takeout-20260208T101010Z-001.zip'
    Invoke-El MainAction
    Wait-Per { (Get-Testo ProgressTitle) -eq 'Tutto scaricato' -and (Get-Testo ProgressNote) -match 'zip' } 120
    Assert-Uguale 'video ripreso' (Get-Item "$dest\2024\Senza mese\grande.mp4").Length (3000MB)
    Remove-Item "$dest\2024\Senza mese\grande.mp4"
    # --- esportazioni periodiche: la prossima si importa da sola
    New-Zip 'takeout-20260301T101010Z-001.zip' ([ordered]@{ "$anno/marzo.jpg" = 'marzo' })
    Invoke-El SideAction; Use-Zip 1
    Invoke-El OptionsButton; Wait-Per { Get-El OptAuto }; Switch-El OptAuto; Save-Foto 'g5-opzioni'; Invoke-El OptOk
    Assert-Uguale 'opzione accesa' (Get-Testo OptionsSummary) 'Importo da solo le nuove esportazioni'
    Import-Zip
    New-Zip 'takeout-20260401T101010Z-001.zip' ([ordered]@{ "$anno/aprile.jpg" = 'aprile' })
    Wait-Per { Test-Path "$dest\2024\Senza mese\aprile.jpg" } 30
    Wait-Per { (Get-Zip) -eq '' }
    'ok: importata da sola'
    Assert-Uguale 'solo foto e video' @(Get-ChildItem $dest -Recurse -File | Where-Object { $_.Extension -notin '.jpg', '.png', '.heic', '.mp4', '.mov' }).Count '0'
}
catch { Save-Foto 'g-errore'; throw }
finally { Stop-Prova }
