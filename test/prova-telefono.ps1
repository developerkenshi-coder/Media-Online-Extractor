# Telefoni finti (Android e iPhone), importati dalla finestra vera; poi le interfacce di Windows per quelli veri.
param([string]$Lavoro)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\guida.ps1"
Add-Type -AssemblyName System.Drawing
$script:foto = Join-Path $Lavoro 'foto-telefono'
$telefoni = Join-Path $Lavoro 'telefoni'
$dest = Join-Path $Lavoro 'telefono à €'
foreach ($d in $telefoni, $dest) { if (Test-Path $d) { Remove-Item -Recurse -Force $d } }
New-Item -ItemType Directory -Force $script:foto, $telefoni | Out-Null
$env:FINTO_TELEFONO = $telefoni
$env:FINTO_FOTO = Join-Path $Lavoro 'richiesta-foto.txt'
$exe = Join-Path $PSScriptRoot '..\uscita\prova.exe'

function Add-File($percorso, $contenuto, $data = '2024-03-10 12:00') {
    $f = Join-Path $telefoni $percorso
    New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null
    $b = if ($contenuto -is [byte[]]) { $contenuto } else { [Text.Encoding]::UTF8.GetBytes($contenuto) }
    [IO.File]::WriteAllBytes($f, $b)
    [IO.File]::SetLastWriteTime($f, [datetime]$data)
}
function New-Jpeg($data) {
    $b = New-Object Drawing.Bitmap 64, 48
    $p = [Runtime.Serialization.FormatterServices]::GetUninitializedObject([Drawing.Imaging.PropertyItem])
    $p.Id = 0x9003; $p.Type = 2; $p.Value = [Text.Encoding]::ASCII.GetBytes("$data`0"); $p.Len = $p.Value.Length
    $b.SetPropertyItem($p)
    $m = New-Object IO.MemoryStream; $b.Save($m, [Drawing.Imaging.ImageFormat]::Jpeg); $b.Dispose()
    , $m.ToArray()
}
function Get-File($cartella = $dest) { (Get-ChildItem $cartella -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($cartella.Length + 1) } | Sort-Object) -join '|' }
function Get-Impronta($cartella) { (Get-ChildItem $cartella -Recurse -Force -File | Sort-Object FullName | ForEach-Object { "$($_.FullName)|$((Get-FileHash $_.FullName).Hash)|$($_.LastWriteTimeUtc.Ticks)" }) -join "`n" }
function Wait-Conteggio { Wait-Per { (Get-Testo CountTotal) -match '^\d' } }
function Get-Conteggi { "$(Get-Testo CountTotal) / $(Get-Testo CountPhotos) / $(Get-Testo CountVideos)" }
function Import-Telefono($titolo = 'Tutto scaricato') { Invoke-El StartButton; Wait-Per { (Get-Testo ProgressTitle) -eq $titolo } 60 }

# --- le interfacce di Windows rispondono, anche senza un telefono vero
$programmaDiProva = [Reflection.Assembly]::LoadFrom((Resolve-Path $exe))
$wpd = $programmaDiProva.GetType('MediaOnlineExtractor.Wpd')
$nascosti = [Reflection.BindingFlags]'Static, Instance, Public, NonPublic'
"telefoni veri collegati -> $($wpd.GetMethod('Elenco', $nascosti).Invoke($null, @()).Count)"
$valori = $wpd.GetMethod('Presentazione', $nascosti).Invoke($null, @())
$iv = $wpd.GetNestedType('IPortableDeviceValues', $nascosti); $chiave = $wpd.GetNestedType('Chiave', $nascosti)
$programma = [guid]'204d9f0c-2292-4080-9f42-40664e70f859'
$r = @([Activator]::CreateInstance($chiave, @($programma, [uint32]2)), $null); [void]$iv.GetMethod('GetStringValue').Invoke($valori, $r)
Assert-Uguale 'nome del programma' $r[1] 'Media Online Extractor'
$r = @([Activator]::CreateInstance($chiave, @($programma, [uint32]9)), [uint32]0); [void]$iv.GetMethod('GetUnsignedIntegerValue').Invoke($valori, $r)
Assert-Uguale 'accesso richiesto (sola lettura)' ('{0:X8}' -f $r[1]) '80000000'
$r = @([Activator]::CreateInstance($chiave, @($programma, [uint32]77)), [uint64]0)
Assert-Uguale 'dato che manca, senza eccezioni' ($iv.GetMethod('GetUnsignedLargeIntegerValue').Invoke($valori, $r) -lt 0) 'True'

Start-Prova $exe
try {
    # --- nessun telefono, poi uno bloccato
    Invoke-El PhoneButton
    Wait-Per { (Get-Testo PhoneFound) -eq 'Nessun telefono, per ora.' }
    Save-Foto 't1-attesa'
    New-Item -ItemType Directory "$telefoni\Galaxy di Zoë" | Out-Null
    Wait-Per { (Get-Testo PhoneFound) -like 'Trovato: Galaxy di Zoë. Sbloccalo*' }

    # --- sbloccato: lo legge da solo
    $g = 'Galaxy di Zoë\Memoria interna'
    Add-File "$g\DCIM\Camera\20240310_120000.jpg" 'galaxy uno'
    Add-File "$g\DCIM\Camera\exif.jpg" (New-Jpeg '2021:02:03 04:05:06')
    Add-File "$g\DCIM\Camera\video.mp4" 'galaxy video' '2024-04-10 12:00'
    Add-File "$g\DCIM\.thumbnails\mini.jpg" 'no'
    Add-File "$g\DCIM\Camera\.trashed-1-x.jpg" 'no'
    Add-File "$g\DCIM\Camera\note.txt" 'no'
    Add-File "$g\Pictures\Screenshots\schermata.png" 'schermata'
    Add-File "$g\Music\copertina.jpg" 'no'
    Add-File "$g\Android\data\app\cache.jpg" 'no'
    Add-File "$g\Android\media\com.whatsapp\WhatsApp\Media\WhatsApp Images\IMG-1.jpg" 'whatsapp'
    Add-File "$g\Android\media\com.whatsapp\WhatsApp\Media\WhatsApp Images\Sent\IMG-1.jpg" 'whatsapp inviata'
    Add-File "$g\Android\media\com.whatsapp\WhatsApp\Media\WhatsApp Video\VID-1.mp4" 'whatsapp video'
    Add-File "$g\Android\media\com.whatsapp\WhatsApp\Media\.Statuses\stato.jpg" 'no'
    Add-File "$g\Android\media\com.whatsapp\WhatsApp\Media\WhatsApp Stickers\s.webp" 'no'
    Add-File "$g\Android\media\com.whatsapp\WhatsApp\Media\WhatsApp Voice Notes\202410\v.opus" 'no'
    Add-File "$g\Android\media\com.whatsapp.w4b\WhatsApp Business\Media\WhatsApp Business Images\IMG-2.jpg" 'whatsapp lavoro'
    Add-File "$g\Android\media\org.telegram.messenger\Telegram\Telegram Images\tg.jpg" 'telegram'
    Add-File "$g\Pictures\Instagram\ig.jpg" 'instagram'
    Add-File 'Galaxy di Zoë\Scheda SD\DCIM\Camera\scheda.jpg' 'scheda' '2023-12-31 23:30'
    $prima = Get-Impronta "$telefoni\Galaxy di Zoë"
    # lo sblocco può capitare mentre i file finti si stanno creando: si rilegge da capo
    Wait-Conteggio; Invoke-El SummaryLogout; Wait-Per { Get-El PhoneButton }; Invoke-El PhoneButton; Wait-Conteggio
    Assert-Uguale 'Android, conteggi' (Get-Conteggi) '11 / 9 / 2'
    Assert-Uguale 'cartelle inutili saltate' "$([bool](Select-String "$telefoni\Galaxy di Zoë.letture" -Pattern 'Voice Notes|Stickers' -Quiet)), $([bool](Select-String "$telefoni\Galaxy di Zoë.letture" -Pattern 'Business Images' -Quiet))" 'False, True'
    Assert-Uguale 'cartella proposta' (Get-Valore Destination) "$([Environment]::GetFolderPath('MyPictures'))\Foto dal telefono\Galaxy di Zoë"
    Assert-Uguale 'opzioni nascoste' "$([bool](Get-El OptionsButton)), $([bool](Get-El Watch))" 'False, False'
    "nota -> $(Get-Testo SummaryNote)"
    Set-Testo Destination $dest
    Switch-El Remember
    Start-Sleep -Milliseconds 300; Save-Foto 't2-riepilogo'
    Import-Telefono
    Start-Sleep 1; Save-Foto 't3-fine'
    $attesi = '2021\02\exif.jpg', '2023\12\scheda.jpg', '2024\03\20240310_120000.jpg', '2024\03\schermata.png', '2024\04\video.mp4',
        'WhatsApp\Mandate\2024\03\IMG-1.jpg', 'WhatsApp\Ricevute\2024\03\IMG-1.jpg', 'WhatsApp\Ricevute\2024\03\VID-1.mp4', 'WhatsApp Business\Ricevute\2024\03\IMG-2.jpg',
        'Telegram\2024\03\tg.jpg', 'Instagram\2024\03\ig.jpg'
    Assert-Uguale 'Android, file' (Get-File) (($attesi | Sort-Object) -join '|')
    Assert-Uguale 'salvati' (Get-Testo ProgressSaved) 'File salvati ora: 11'
    Assert-Uguale 'data del file' (Get-Item "$dest\2023\12\scheda.jpg").LastWriteTime.ToString('yyyy-MM-dd HH:mm') '2023-12-31 23:30'
    Assert-Uguale 'telefono intatto' ((Get-Impronta "$telefoni\Galaxy di Zoë") -ceq $prima) 'True'

    # --- di nuovo: solo la foto nuova
    Add-File "$g\DCIM\Camera\nuova.jpg" 'nuova' '2024-05-10 12:00'
    Invoke-El SideAction; Wait-Conteggio
    Assert-Uguale 'seconda importazione, conteggi' (Get-Conteggi) '12 / 10 / 2'
    Import-Telefono
    Assert-Uguale 'salvata solo la nuova' (Get-Testo ProgressSaved) 'File salvati ora: 1'

    # --- un iPhone, mentre l'altro è ancora collegato
    $i = 'iPhone\Internal Storage'
    Invoke-El PhoneButton
    Wait-Per { (Get-Testo PhoneFound) -eq "Già nell'elenco: Galaxy di Zoë" }
    New-Item -ItemType Directory "$telefoni\iPhone\Internal Storage" -Force | Out-Null
    Wait-Per { (Get-El PhoneError) -and (Get-Testo PhoneError) -like 'Su questo telefono non vedo foto*' }
    Save-Foto 't4-vuoto'
    Add-File "$i\202401__\IMG_0001.HEIC" 'live'
    Add-File "$i\202401__\IMG_0001.MOV" 'live video'
    Add-File "$i\202401__\IMG_0001.AAE" 'modifiche'
    Add-File "$i\DCIM\100APPLE\IMG_0001.HEIC" 'omonima'
    Invoke-Nome 'Importa da iPhone'; Wait-Conteggio
    Assert-Uguale 'iPhone, conteggi' (Get-Conteggi) '3 / 2 / 1'
    "nota -> $(Get-Testo SummaryNote)"
    $destI = Join-Path $Lavoro 'iphone'; if (Test-Path $destI) { Remove-Item -Recurse -Force $destI }
    Set-Testo Destination $dest; Invoke-El StartButton
    Wait-Per { (Get-El SummaryError) -and (Get-Testo SummaryError) -like 'Un altro account usa già questa cartella*' }
    Set-Testo Destination $destI; Import-Telefono
    Assert-Uguale 'iPhone, file' (Get-File $destI) '2024\03\IMG_0001 (2).HEIC|2024\03\IMG_0001.HEIC|2024\03\IMG_0001.MOV'

    # --- file che il telefono non riesce a dare
    Add-File "$i\202402__\incompleto.jpg" ('x' * 9000)
    Add-File "$i\202402__\illeggibile.jpg" 'x'
    Add-File "$i\202402__\sana.jpg" 'sana'
    Invoke-El SideAction; Wait-Conteggio; Import-Telefono 'Mancano alcuni file'
    Assert-Uguale 'nota dei mancanti' (Get-Testo ProgressNote) '2 file non sono stati scaricati. Premi Riprendi per riprovare solo quelli. Su iPhone scegli "Mantieni originali" nelle impostazioni di Foto, in fondo.'
    Assert-Uguale 'incompleto scartato, sana salvata' "$(@(Get-ChildItem $destI -Recurse -Filter 'incompleto*').Count), $(@(Get-ChildItem $destI -Recurse -Filter 'sana.jpg').Count), $(@(Get-ChildItem $destI -Recurse -Filter '*part').Count)" '0, 1, 0'
    Remove-Item "$telefoni\$i\202402__\incompleto.jpg", "$telefoni\$i\202402__\illeggibile.jpg"

    # --- cavo staccato a metà, poi ripresa
    Add-File "$i\202403__\aaa-lento.mov" ('y' * 60000)
    Invoke-El MainAction
    Wait-Per { Get-ChildItem $destI -Recurse -Filter '*.takeout-part' }
    [IO.File]::WriteAllText("$telefoni\iPhone.scollegato", '')
    Wait-Per { (Get-Testo ProgressTitle) -eq 'Importazione interrotta' }
    Assert-Uguale 'nota del distacco' (Get-Testo ProgressNote) 'Il telefono non è più raggiungibile. Ricollegalo e sbloccalo, poi riprova.'
    Save-Foto 't5-scollegato'
    Invoke-El MainAction; Start-Sleep 1
    Wait-Per { (Get-Testo ProgressTitle) -eq 'Importazione interrotta' }
    Remove-Item "$telefoni\iPhone.scollegato"
    # --- fermata a mano, poi ripresa
    Invoke-El MainAction
    Wait-Per { Get-ChildItem $destI -Recurse -Filter '*.takeout-part' }
    Invoke-El SideAction; Wait-Per { (Get-Testo ProgressTitle) -eq 'Download fermato' }
    Assert-Uguale 'parziali dopo lo stop' @(Get-ChildItem $destI -Recurse -Filter '*.takeout-part').Count '0'
    Invoke-El MainAction; Wait-Per { (Get-Testo ProgressTitle) -eq 'Tutto scaricato' } 40
    Assert-Uguale 'video ripreso' (Get-Item "$destI\2024\03\aaa-lento.mov").Length '60000'
    Assert-Uguale 'salvati alla ripresa' (Get-Testo ProgressSaved) 'File salvati ora: 1'

    # --- due telefoni nuovi insieme: sceglie l'utente
    Add-File 'Pixel\Interna\DCIM\Camera\p.jpg' 'pixel'
    Add-File 'Xiaomi\Interna\DCIM\Camera\x.jpg' 'xiaomi'
    Invoke-El PhoneButton
    Wait-Per { (Get-Testo PhoneFound) -eq 'Scegli quale importare:' }
    Start-Sleep 1; Save-Foto 't6-scelta'
    Invoke-Nome 'Importa da Xiaomi'; Wait-Conteggio
    Assert-Uguale 'elenco' (Get-Elenco) 'Galaxy di Zoë: Completato | iPhone: Completato | Xiaomi: Pronto: 1 elementi'
    Stop-Prova

    # --- riapertura: resta solo il telefono ricordato, con la sua cartella
    Start-Prova $exe
    Wait-Conteggio
    Assert-Uguale 'dopo la riapertura' "$(Get-Elenco), $(Get-Valore Destination)" "Galaxy di Zoë: Pronto: 12 elementi, $dest"
    Import-Telefono
    Assert-Uguale 'niente di nuovo' (Get-Testo ProgressSaved) 'File salvati ora: 0'
}
catch { Save-Foto 't-errore'; "elenco -> $(Get-Elenco)"; throw }
finally { Stop-Prova }
