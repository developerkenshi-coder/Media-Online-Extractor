# Google Foto: esportazioni finte di Takeout, importate dalla finestra vera.
param([string]$Lavoro)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\guida.ps1"
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$script:foto = Join-Path $Lavoro 'foto-takeout'
$download = Join-Path $Lavoro 'download'
$dest = Join-Path $Lavoro 'google à €'
foreach ($d in $download, $dest) { if (Test-Path $d) { Remove-Item -Recurse -Force $d } }
New-Item -ItemType Directory -Force $script:foto, $download | Out-Null
$env:FINTO_DOWNLOAD = $download
$env:FINTO_FOTO = Join-Path $Lavoro 'richiesta-foto.txt'
$radice = 'Takeout/Google Foto'
$anno = "$radice/Foto da 2024"

function New-Zip($nome, $voci) {
    $z = [IO.Compression.ZipFile]::Open("$download\$nome.tmp", 'Create')
    foreach ($v in $voci.GetEnumerator()) {
        $s = $z.CreateEntry($v.Key).Open()
        $b = [Text.Encoding]::UTF8.GetBytes($v.Value); $s.Write($b, 0, $b.Length); $s.Close()
    }
    $z.Dispose()
    Move-Item "$download\$nome.tmp" "$download\$nome" # come il browser: il nome vero arriva alla fine
}
function Json($titolo, $mese) {
    $t = [DateTimeOffset]::new(2024, $mese, 15, 12, 0, 0, [TimeSpan]::Zero).ToUnixTimeSeconds()
    '{"title":"' + $titolo + '","photoTakenTime":{"timestamp":"' + $t + '","formatted":"x"}}'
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
    New-Zip 'takeout-20260207T101010Z-001.zip' ([ordered]@{ "$anno/rotta.jpg" = 'contenuto'; "$anno/sana.jpg" = 'sana' })
    $b = [IO.File]::ReadAllBytes($z); $b[30 + [BitConverter]::ToUInt16($b, 26) + [BitConverter]::ToUInt16($b, 28)] = 7; [IO.File]::WriteAllBytes($z, $b)
    Use-Zip 1; Import-Zip 'Mancano alcuni file'
    "nota -> $(Get-Testo ProgressNote)"
    Assert-Uguale 'zip con errori' (Get-Zip) 'takeout-20260207T101010Z-001.zip'
    Assert-Uguale 'foto sana' (Test-Path "$dest\2024\Senza mese\sana.jpg") 'True'
    Assert-Uguale 'foto rotta' (Test-Path "$dest\2024\Senza mese\rotta.jpg*") 'False'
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
    Assert-Uguale 'solo foto e video' @(Get-ChildItem $dest -Recurse -File | Where-Object { $_.Extension -notin '.jpg', '.png', '.heic', '.mp4' }).Count '0'
}
catch { Save-Foto 'g-errore'; throw }
finally { Stop-Prova }
