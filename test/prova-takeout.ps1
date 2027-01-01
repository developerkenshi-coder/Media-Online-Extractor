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
    Assert-Uguale 'solo foto e video' @(Get-ChildItem $dest -Recurse -File | Where-Object { $_.Extension -notin '.jpg', '.png', '.heic', '.mp4' }).Count '0'
}
catch { Save-Foto 'g-errore'; throw }
finally { Stop-Prova }
