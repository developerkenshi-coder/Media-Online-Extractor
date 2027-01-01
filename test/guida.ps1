# Funzioni per guidare la finestra vera nelle prove (UI Automation).
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$script:A = [Windows.Automation.AutomationElement]
function Start-Prova($exe) {
    $script:proc = Start-Process $exe -PassThru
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
function Stop-Prova { [void]$script:proc.CloseMainWindow(); if (-not $script:proc.WaitForExit(15000)) { 'NON CHIUSO'; $script:proc.Kill() } }
