# Percorso completo con il motore finto. Uso: prova-flusso.ps1 <cartella di lavoro> [scenario]
param([string]$Lavoro, [string]$Scenario = '')
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\guida.ps1"
$script:foto = Join-Path $Lavoro "foto$Scenario"
$dest = Join-Path $Lavoro "destinazione$Scenario à €"
New-Item -ItemType Directory -Force $script:foto | Out-Null
if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
$traccia = Join-Path $Lavoro "argomenti$Scenario.txt"
if (Test-Path $traccia) { Remove-Item $traccia }
$env:FINTO_TRACCIA = $traccia
$env:FINTO_SCENARIO = $Scenario
$env:FINTO_FOTO = Join-Path $Lavoro "richiesta-foto.txt"
$completo = $Scenario -eq ''

Start-Prova (Join-Path $PSScriptRoot '..\uscita\prova.exe')
try {
    if ($completo) { Start-Sleep 1; Save-Foto '1-accesso' }
    Set-Testo Email 'cliente.prova@example.com'
    if ($completo) {
        Set-Testo Password 'sbagliata'; Invoke-El LoginButton
        Start-Sleep 1; Save-Foto '2-attesa'
        Wait-Per { (Get-El LoginError) -and (Get-Testo LoginError) }
        "password errata -> $(Get-Testo LoginError)"; Save-Foto '3-password-errata'
    }
    Set-Testo Password 'giusta'; Invoke-El LoginButton
    Wait-Per { Get-El Code }
    if ($completo) {
        Start-Sleep -Milliseconds 400; Save-Foto '4-codice'
        Set-Testo Code '99 99-99x9'; "codice ripulito -> $((Get-El Code).GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern).Current.Value)"
        Invoke-El CodeButton
        Wait-Per { (Get-El CodeError) -and (Get-Testo CodeError) -like '*non corretto*' }
        "codice errato -> $(Get-Testo CodeError)"; Save-Foto '5-codice-errato'
        Invoke-Nome (([char]0x2022).ToString() | ForEach-Object { "Invia un SMS al numero ($_$_$_) $_$_$_-$_$_" + '12' })
        Wait-Per { (Get-Testo CodeHint) -like '*via SMS*' }
        "sms -> $(Get-Testo CodeHint)"; Save-Foto '6-sms'
    }
    Set-Testo Code '123456'; Invoke-El CodeButton
    if ($Scenario -eq 'adp') { Wait-Per { (Get-El LoginBusy) -and (Get-Testo LoginBusy) -like '*Protezione avanzata*' -or (Get-Testo SummaryNote) -like '*Protezione avanzata*' }; 'adp -> richiesta spiegata' }
    if ($Scenario -eq 'adpscade') { Wait-Per { (Get-El LoginError) -and (Get-Testo LoginError) }; "adp -> $(Get-Testo LoginError)"; Save-Foto 'adp'; return }
    if ($completo) { Wait-Per { Get-El CountTotal }; Save-Foto '7-conteggio' }
    Wait-Per { (Get-Testo CountVideos) -eq '936' }
    "conteggi -> $(Get-Testo CountTotal) / $(Get-Testo CountPhotos) / $(Get-Testo CountVideos)"
    Set-Testo Destination $dest
    if ($completo) { Start-Sleep -Milliseconds 300; Save-Foto '8-riepilogo' }
    if ($Scenario -eq 'ogniora') { Select-Voce Watch 'Ogni ora' }
    Invoke-El StartButton
    if ($completo) {
        Wait-Per { [int](Get-Testo ProgressCount) -gt 80 }
        "a meta -> $(Get-Testo ProgressCount) $(Get-Testo ProgressOf), $(Get-Testo Percent)"; Save-Foto '9-download'
        Invoke-El SideAction
        Wait-Per { (Get-Testo ProgressTitle) -eq 'Download fermato' }
        Start-Sleep -Milliseconds 800; "fermato -> $(Get-Testo ProgressCount), $(Get-Testo Percent)"; Save-Foto '10-fermato'
        Invoke-El MainAction
    }
    Wait-Per { (Get-Testo ProgressTitle) -match 'Tutto|Mancano|interrotto|esaurito' } 40
    Start-Sleep 1
    "fine -> $(Get-Testo ProgressTitle) | $(Get-Testo Percent) | $(Get-Testo ProgressCount) | $(Get-Testo ProgressSaved) | $(Get-Testo ProgressNote)"
    Save-Foto "11-fine"
    if ($Scenario -eq "pieno") { Invoke-El SideAction; Wait-Per { Get-El Destination }; "cambia cartella -> $(Get-Testo CountTotal), scarica attivo $((Get-El StartButton).Current.IsEnabled)" }
    "cartelle -> $((Get-ChildItem $dest -Recurse -File | ForEach-Object { $_.DirectoryName.Substring((Get-Item $dest).FullName.Length) } | Sort-Object -Unique) -join ', ')"
    "file su disco -> $((Get-ChildItem $dest -Recurse -File).Count)"
}
finally {
    Stop-Prova
    Start-Sleep 1
    "residui -> cartelle $(@(Get-ChildItem $env:TEMP -Directory -Filter 'MediaOnlineExtractorProva-*').Count), processi $(@(Get-Process | Where-Object { $_.Path -like '*MediaOnlineExtractorProva-*' }).Count)"
    'password negli argomenti -> ' + [bool](Select-String -Path $traccia -Pattern 'giusta|sbagliata' -Quiet)
    Get-Content $traccia | Select-Object -Last 1
}
