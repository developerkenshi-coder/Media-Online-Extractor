# Crea "Media Online Extractor.exe" con il compilatore già presente in Windows (nessuna installazione).
# -Prova crea invece la versione di test con il motore finto; con -MotoreVero, con quello ufficiale.
param([switch]$Prova, [switch]$MotoreVero)
$ErrorActionPreference = 'Stop'
$qui = $PSScriptRoot
$fw = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"
$csc = "$fw\csc.exe"
$uscita = Join-Path $qui 'uscita'
New-Item -ItemType Directory -Force $uscita | Out-Null

# --- icona: la nuvola con la freccia ---
$ico = Join-Path $uscita 'icona.ico'
Add-Type -AssemblyName PresentationCore, WindowsBase
$immagini = foreach ($lato in 256, 48, 32, 16) {
    $v = New-Object Windows.Media.DrawingVisual
    $c = $v.RenderOpen()
    $c.PushTransform((New-Object Windows.Media.ScaleTransform ($lato / 256), ($lato / 256)))
    $pennello = { param($s) (New-Object Windows.Media.BrushConverter).ConvertFromString($s) }
    $c.DrawGeometry((& $pennello '#0F766E'), $null, [Windows.Media.Geometry]::Parse('M62,190 A46,46 0 0 1 44,101 A46,46 0 0 1 92,68 A60,60 0 0 1 200,88 A52,52 0 0 1 200,190 Z'))
    $c.DrawGeometry((& $pennello '#FFC04A'), $null, [Windows.Media.Geometry]::Parse('M112,112 H144 V172 H176 L128,226 L80,172 H112 Z'))
    $c.Close()
    $b = New-Object Windows.Media.Imaging.RenderTargetBitmap $lato, $lato, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $b.Render($v)
    $e = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $e.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($b))
    $m = New-Object IO.MemoryStream
    $e.Save($m)
    , @($lato, $m.ToArray())
}
$w = New-Object IO.BinaryWriter ([IO.File]::Create($ico))
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$immagini.Count)
$pos = 6 + 16 * $immagini.Count
foreach ($i in $immagini) {
    $l = [byte]($i[0] % 256)
    $w.Write($l); $w.Write($l); $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]32)
    $w.Write([uint32]$i[1].Length); $w.Write([uint32]$pos)
    $pos += $i[1].Length
}
foreach ($i in $immagini) { $w.Write([byte[]]$i[1]) }
$w.Close()

# --- motore ---
if ($Prova -and -not $MotoreVero) {
    $motore = Join-Path $uscita 'motore-finto.exe'
    & $csc /nologo /codepage:65001 "/out:$motore" "$qui\test\MotoreFinto.cs"
    if ($LASTEXITCODE) { throw 'Compilazione del motore finto non riuscita' }
    $exe = Join-Path $uscita 'prova.exe'
    $define = '/define:PROVA'
} else {
    $motore = Join-Path $qui 'motore\icloudpd-1.37.1-windows-amd64.exe'
    $atteso = '79ee55cf4e26a5690aea2469c845ffc5309583e08a182dcf67b88a06df699ee4'
    if (-not (Test-Path $motore)) {
        # non sta nel repository: si scarica dalla pagina ufficiale e si controlla l'impronta
        Write-Host 'Scarico icloudpd 1.37.1...'
        New-Item -ItemType Directory -Force (Split-Path $motore) | Out-Null
        [Net.ServicePointManager]::SecurityProtocol = 'Tls12'
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest 'https://github.com/icloud-photos-downloader/icloud_photos_downloader/releases/download/v1.37.1/icloudpd-1.37.1-windows-amd64.exe' -OutFile $motore -UseBasicParsing
    }
    if ((Get-FileHash $motore -Algorithm SHA256).Hash -ne $atteso) { throw 'Il motore icloudpd non corrisponde a quello ufficiale' }
    $exe = Join-Path $uscita 'Media Online Extractor.exe'
    if ($Prova) { $exe = Join-Path $uscita 'prova-motore-vero.exe'; $define = '/define:PROVA' }
}

# --- programma ---
& $csc /nologo /target:winexe /platform:x64 /optimize+ /codepage:65001 /warn:4 "/out:$exe" $define `
    "/win32icon:$ico" "/win32manifest:$qui\src\app.manifest" `
    "/lib:$fw\WPF" /r:PresentationCore.dll /r:PresentationFramework.dll /r:WindowsBase.dll `
    /r:System.Xaml.dll /r:System.Web.Extensions.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll `
    /r:System.IO.Compression.dll /r:System.IO.Compression.FileSystem.dll /r:System.Security.dll `
    "/resource:$motore,motore.exe" "/resource:$qui\src\Finestra.xaml,finestra.xaml" "/resource:$ico,icona.ico" `
    "$qui\src\Finestra.cs" "$qui\src\Account.cs" "$qui\src\Motore.cs" "$qui\src\Memoria.cs" "$qui\src\Importatore.cs" "$qui\src\ArchivioZip.cs" "$qui\src\Takeout.cs" "$qui\src\Telefono.cs" "$qui\src\Scena.cs" "$qui\src\SceltaCartella.cs" "$qui\src\Metadati.cs" "$qui\src\Sistema.cs" "$qui\src\Testi.cs" "$qui\src\Tema.cs"
if ($LASTEXITCODE) { throw 'Compilazione non riuscita' }
Get-Item $exe | Select-Object Name, Length
