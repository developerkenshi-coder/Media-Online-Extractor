# Funzioni per guidare la finestra vera nelle prove (UI Automation).
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$script:A = [Windows.Automation.AutomationElement]
$env:FINTO_SPAZIO = '9000000000000' # il disco del PC delle prove può essere quasi pieno
function Start-Prova($exe, [switch]$Aperto) {
    $p = Start-Process $exe -PassThru
    if (-not $Aperto) { $script:proc = $p } # già in background: il secondo avvio mostra la finestra del primo
    foreach ($i in 1..60) { Start-Sleep -Milliseconds 250; $script:proc.Refresh(); if ($script:proc.MainWindowHandle -ne 0) { break } }
    $script:hwnd = $script:proc.MainWindowHandle
    $script:win = $A::FromHandle($script:hwnd)
}
function Get-El($id) {
    $c = New-Object Windows.Automation.PropertyCondition($A::AutomationIdProperty, $id)
    $e = $script:win.FindFirst('Descendants', $c)
    if ($e -and -not $e.Current.IsOffscreen) { $e } # le pagine nascoste restano nell'albero
}
function Get-Testo($id) { $e = Get-El $id; if ($e) { $e.Current.Name } }
function Set-Testo($id, $v) { (Get-El $id).GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern).SetValue($v) }
function Invoke-El($id) { (Get-El $id).GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke() }
function Invoke-Nome($n) {
    $c = New-Object Windows.Automation.PropertyCondition($A::NameProperty, $n)
    $script:win.FindFirst('Descendants', $c).GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
}
function Wait-Per([scriptblock]$b, $sec = 25) {
    $t = [Diagnostics.Stopwatch]::StartNew()
    while ($t.Elapsed.TotalSeconds -lt $sec) { if (& $b) { return }; Start-Sleep -Milliseconds 200 }
    throw "Tempo scaduto: $b"
}
function Save-Foto($nome) {
    # la versione di prova disegna da sola la propria finestra
    [IO.File]::WriteAllText("$env:FINTO_FOTO.tmp", (Join-Path $script:foto "$nome.png"))
    Move-Item "$env:FINTO_FOTO.tmp" $env:FINTO_FOTO
    Wait-Per { -not (Test-Path $env:FINTO_FOTO) } 10
}
function Get-Valore($id) { (Get-El $id).GetCurrentPattern([Windows.Automation.ValuePattern]::Pattern).Current.Value }
function Switch-El($id) { (Get-El $id).GetCurrentPattern([Windows.Automation.TogglePattern]::Pattern).Toggle() }
function Select-El($id) { (Get-El $id).GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Select() }
function Get-Righe { $c = New-Object Windows.Automation.PropertyCondition($A::ControlTypeProperty, [Windows.Automation.ControlType]::ListItem); @((Get-El Accounts).FindAll('Children', $c)) }
function Select-Voce($id, $nome) {
    $menu = Get-El $id
    $menu.GetCurrentPattern([Windows.Automation.ExpandCollapsePattern]::Pattern).Expand(); Start-Sleep -Milliseconds 300
    $menu.FindFirst('Descendants', (New-Object Windows.Automation.PropertyCondition($A::NameProperty, $nome))).GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Select()
    $menu.GetCurrentPattern([Windows.Automation.ExpandCollapsePattern]::Pattern).Collapse()
}
function Switch-Nome($n) { $script:win.FindFirst('Descendants', (New-Object Windows.Automation.AndCondition((New-Object Windows.Automation.PropertyCondition($A::NameProperty, $n)), (New-Object Windows.Automation.PropertyCondition($A::ControlTypeProperty, [Windows.Automation.ControlType]::CheckBox))))).GetCurrentPattern([Windows.Automation.TogglePattern]::Pattern).Toggle() }
function Select-Account($nome) { (Get-Righe | Where-Object { $_.Current.Name -eq $nome }).GetCurrentPattern([Windows.Automation.SelectionItemPattern]::Pattern).Select() }
function Get-Elenco { (Get-Righe | ForEach-Object { "$($_.Current.Name): $($_.Current.HelpText)" }) -join ' | ' }
function Connect-Account($nome) {
    Set-Testo Email $nome; Set-Testo Password 'giusta'; Invoke-El LoginButton
    Wait-Per { (Get-Elenco) -like "*${nome}: Serve il codice*" }; Set-Testo Code '123456'; Invoke-El CodeButton
    Wait-Per { (Get-Testo CountVideos) -eq '936' }
}
function Assert-Uguale($cosa, $trovato, $atteso) {
    if ("$trovato" -cne "$atteso") { throw "$cosa`: atteso [$atteso], trovato [$trovato]" }
    "ok: $cosa -> $trovato"
}
function Get-Residui { "residui -> cartelle $(@(Get-ChildItem "$env:LOCALAPPDATA\Media Online Extractor*\motore-*", "$env:TEMP\MediaOnlineExtractor*-*" -ErrorAction SilentlyContinue).Count), processi $(@(Get-Process icloudpd -ErrorAction SilentlyContinue).Count)" }
# la X apre sempre la richiesta: chiudere del tutto o restare in background
function Open-Chiusura { [void]$script:proc.CloseMainWindow(); Wait-Per { Get-El CloseExit } 10 }
function Stop-Prova {
    try { $script:proc.Refresh(); if (-not $script:proc.HasExited) { Open-Chiusura; Invoke-El CloseExit } } catch { "chiusura: $_" }
    if (-not $script:proc.WaitForExit(15000)) { 'NON CHIUSO'; $script:proc.Kill() }
}
