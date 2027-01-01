# Account ricordati, sessione scaduta, chiusura in background e secondo avvio, con il motore finto.
param([string]$Lavoro)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\guida.ps1"
Add-Type -Namespace Prova -Name Win -MemberDefinition '[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);'
$exe = Join-Path $PSScriptRoot '..\uscita\prova.exe'
$dati = Join-Path $env:LOCALAPPDATA 'Media Online Extractor Prova' # solo della versione di prova
$script:foto = Join-Path $Lavoro 'foto-ricorda'
New-Item -ItemType Directory -Force $script:foto, "$Lavoro\vuota" | Out-Null
if (Test-Path $dati) { Remove-Item -Recurse -Force $dati }
$env:FINTO_TRACCIA = Join-Path $Lavoro 'argomenti-ricorda.txt'
$env:FINTO_SCENARIO = ''
$env:FINTO_FOTO = Join-Path $Lavoro 'richiesta-foto.txt'
$env:FINTO_DOWNLOAD = "$Lavoro\vuota"
function Get-Dati { (Get-ChildItem $dati -Directory | Sort-Object Name | ForEach-Object Name) -join ', ' }

Start-Prova $exe
try {
    Connect-Account 'mario@example.com'
    Set-Testo Destination "$Lavoro\ricordata"
    Switch-El Remember
    Invoke-El AddButton; Connect-Account 'anna@example.com'
    Invoke-El AddButton; Set-Testo Email 'luca@gmail.com'; Switch-El Remember; Invoke-El LoginButton
    Wait-Per { Get-El ExportFound }
    Start-Sleep -Milliseconds 500; Save-Foto 'r1-esportazione'
}
finally { Stop-Prova }
$json = Get-Content "$dati\account.json" -Raw
Assert-Uguale 'ricordati' ((($json | ConvertFrom-Json) | ForEach-Object Email) -join ', ') 'mario@example.com, luca@gmail.com'
Assert-Uguale 'password su disco' ([bool](Get-ChildItem $dati -Recurse -File | Select-String -Pattern 'giusta' -Quiet)) 'False'
Assert-Uguale 'sessioni rimaste' (Get-Dati) 'account1'

Start-Prova $exe
try {
    Wait-Per { (Get-Testo CountVideos) -eq '936' }
    Assert-Uguale 'riaperto senza password' (Get-Elenco) 'mario@example.com: Pronto: 12.480 elementi | luca@gmail.com: In attesa dei file'
    Assert-Uguale 'cartella ricordata' (Get-Valore Destination) "$Lavoro\ricordata"

    Open-Chiusura; Save-Foto 'r2-chiusura'
    Invoke-El CloseCancel; Wait-Per { -not (Get-El CloseExit) }
    Assert-Uguale 'annullata' ([Prova.Win]::IsWindowVisible($script:hwnd)) 'True'
    Open-Chiusura; Invoke-El CloseHide
    Wait-Per { -not [Prova.Win]::IsWindowVisible($script:hwnd) }
    Start-Sleep 2
    Assert-Uguale 'in background, chiuso' $script:proc.HasExited 'False'
    $secondo = Start-Process $exe -PassThru
    Assert-Uguale 'secondo avvio, uscito' $secondo.WaitForExit(15000) 'True'
    Wait-Per { [Prova.Win]::IsWindowVisible($script:hwnd) }
    'ok: il secondo avvio riapre la finestra'
}
finally { Stop-Prova }

Remove-Item "$dati\account1\sessione.txt" # come una sessione Apple scaduta
Start-Prova $exe
try {
    Wait-Per { (Get-El LoginError) -and (Get-Testo LoginError) }
    Assert-Uguale 'scaduta' (Get-Testo LoginError) 'La sessione Apple è scaduta. Scrivi di nuovo la password.'
    Set-Testo Password 'giusta'; Invoke-El LoginButton
    Wait-Per { Get-El Code }; Set-Testo Code '123456'; Invoke-El CodeButton
    Wait-Per { (Get-Testo CountVideos) -eq '936' }
    Switch-El Remember
    Select-Account 'luca@gmail.com'; Invoke-El ExportLogout
    Wait-Per { (Get-Righe).Count -eq 1 }
}
finally { Stop-Prova }
Assert-Uguale 'dimenticati' (Get-Content "$dati\account.json" -Raw) '[]'
Assert-Uguale 'sessioni dopo aver dimenticato' (Get-Dati) ''
