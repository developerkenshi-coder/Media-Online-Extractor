# Prova un exe con il motore ufficiale (Media Online Extractor.exe o prova-motore-vero.exe). Un proxy inesistente blocca la rete: nulla arriva ad Apple.
param([string]$Exe)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\guida.ps1"
$env:HTTPS_PROXY = $env:HTTP_PROXY = $env:ALL_PROXY = 'http://127.0.0.1:9'
$env:NO_PROXY = ''
Start-Prova $Exe
try {
    "finestra -> $($script:win.Current.Name)"
    Set-Testo Email 'prova@example.invalid'; Set-Testo Password 'valore-finto'
    $t = [Diagnostics.Stopwatch]::StartNew(); Invoke-El LoginButton
    Wait-Per { @(Get-CimInstance Win32_Process -Filter "Name='icloudpd.exe'").Count -gt 0 } 20
    "motore ufficiale avviato, valore-finto negli argomenti -> " + [bool](Get-CimInstance Win32_Process -Filter "Name='icloudpd.exe'" | Where-Object { $_.CommandLine -like '*valore-finto*' })
    Wait-Per { (Get-El LoginError) -and (Get-Testo LoginError) } 60
    "esito dopo $([int]$t.Elapsed.TotalSeconds) s -> $(Get-Testo LoginError)"
}
finally {
    Stop-Prova; Start-Sleep 1
    "residui -> cartelle $(@(Get-ChildItem $env:TEMP -Directory -Filter 'MediaOnlineExtractor*-*').Count), processi $(@(Get-Process icloudpd -ErrorAction SilentlyContinue).Count)"
}
