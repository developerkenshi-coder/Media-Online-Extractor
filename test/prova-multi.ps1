# Tre account insieme con il motore finto: parallelismo, cartelle separate, doppioni rifiutati, un account tolto a metà.
param([string]$Lavoro)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\guida.ps1"
$script:foto = Join-Path $Lavoro 'foto-multi'
$dest = Join-Path $Lavoro 'multi'
New-Item -ItemType Directory -Force $script:foto | Out-Null
if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
$env:FINTO_TRACCIA = Join-Path $Lavoro 'argomenti-multi.txt'
if (Test-Path $env:FINTO_TRACCIA) { Remove-Item $env:FINTO_TRACCIA }
$env:FINTO_SCENARIO = ''
$env:FINTO_FOTO = Join-Path $Lavoro 'richiesta-foto.txt'
function Get-Righe { $c = New-Object Windows.Automation.PropertyCondition($A::ControlTypeProperty, [Windows.Automation.ControlType]::ListItem); @($script:win.FindAll('Descendants', $c)) }
function Select-Account($nome) { (Get-Righe | Where-Object { $_.Current.Name -eq $nome }).GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Select() }
function Get-Elenco { (Get-Righe | ForEach-Object { "$($_.Current.Name): $($_.Current.HelpText)" }) -join ' | ' }
function Connect-Account($nome) {
    Set-Testo Email $nome; Set-Testo Password 'giusta'; Invoke-El LoginButton
    Wait-Per { (Get-Elenco) -like "*${nome}: Serve il codice*" }; Set-Testo Code '123456'; Invoke-El CodeButton
    Wait-Per { (Get-Testo CountVideos) -eq '936' }
}
Start-Prova (Join-Path $PSScriptRoot '..\uscita\prova.exe')
try {
    Connect-Account 'mario@example.com'
    Invoke-El AddButton
    Set-Testo Email 'MARIO@example.com'; Set-Testo Password 'giusta'; Invoke-El LoginButton
    Wait-Per { (Get-El LoginError) -and (Get-Testo LoginError) }
    "doppione -> $(Get-Testo LoginError)"
    Connect-Account 'mario@example.org'
    "cartella proposta al secondo mario -> $((Get-El Destination).GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern).Current.Value | Split-Path -Leaf)"
    Set-Testo Destination "$dest\uno"
    Select-Account 'mario@example.com'; Set-Testo Destination "$dest\UNO\"
    Invoke-El StartButton
    Wait-Per { (Get-El SummaryError) -and (Get-Testo SummaryError) }
    "stessa cartella -> $(Get-Testo SummaryError)"
    Set-Testo Destination "$dest\due"
    "errore dopo il cambio -> [$(if (Get-El SummaryError) { Get-Testo SummaryError })]"
    "pulsante -> $(Get-Testo StartAll)"
    Save-Foto 'm1-pronti'
    Invoke-El StartAll
    Wait-Per { (Get-Testo ProgressCount) -as [int] -gt 20 }
    "insieme -> $(Get-Elenco)"
    $host1 = Get-NetTCPConnection -LocalPort 8080 -State Listen | Where-Object LocalAddress -like '127.0.0.*' | ForEach-Object LocalAddress | Sort-Object
    "motori attivi -> $($host1 -join ', ')"
    Invoke-El AddButton
    Set-Testo Email 'anna@example.com'; Set-Testo Password 'giusta'; Invoke-El LoginButton
    Wait-Per { (Get-Elenco) -like '*anna@example.com: Serve il codice*' }
    Select-Account 'mario@example.org'; Start-Sleep -Milliseconds 900
    "terzo in attesa -> $(Get-Elenco)"; "totale -> $(Get-Testo Overall)"
    Save-Foto 'm2-insieme'
    Select-Account 'anna@example.com'; Set-Testo Code '123456'; Invoke-El CodeButton
    Wait-Per { (Get-Testo CountVideos) -eq '936' }
    Set-Testo Destination "$dest\tre"; Invoke-El StartButton
    Wait-Per { (Get-Elenco) -like '*mario@example.com: Completato*' -and (Get-Elenco) -like '*mario@example.org: Completato*' } 30
    Select-Account 'mario@example.org'; Wait-Per { (Get-Testo SideAction) -eq "Esci dall'account" }; Invoke-El SideAction
    Wait-Per { (Get-Righe).Count -eq 2 }
    "tolto un account mentre un altro scarica -> $(Get-Elenco)"
    Wait-Per { (Get-Elenco) -like '*anna@example.com: Completato*' } 30
    Select-Account 'anna@example.com'; Start-Sleep -Milliseconds 900; Save-Foto 'm3-fine'
    foreach ($c in 'uno', 'due', 'tre') { $file = Get-ChildItem "$dest\$c" -Recurse -File; "$c -> $($file.Count) file, contenuto di: $(($file | Get-Content | Sort-Object -Unique) -join ', ')" }
}
finally {
    Stop-Prova; Start-Sleep 1
    "residui -> cartelle $(@(Get-ChildItem $env:TEMP -Directory -Filter 'MediaOnlineExtractorProva-*').Count), processi $(@(Get-Process | Where-Object { $_.Path -like '*MediaOnlineExtractorProva-*' }).Count)"
    'password negli argomenti -> ' + [bool](Select-String -Path $env:FINTO_TRACCIA -Pattern 'giusta' -Quiet)
}