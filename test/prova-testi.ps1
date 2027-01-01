# Ogni testo della finestra e del codice deve avere la sua versione inglese, e ogni traduzione deve servire.
$ErrorActionPreference = 'Stop'
$src = Join-Path $PSScriptRoot '..\src'
function Read-Testo($f) { [IO.File]::ReadAllText((Join-Path $src $f)) }
$tradotti = [regex]::Matches((Read-Testo 'Testi.cs'), '(?m)^            \{ "((?:[^"\\]|\\.)*)",') | ForEach-Object { $_.Groups[1].Value.Replace('\"', '"') }
$uguali = 'Email', 'Password', 'iCloud', ([char]0x2026).ToString(), '0', '0%', 'Android', 'iPhone'
$usati = @([regex]::Matches((Read-Testo 'Finestra.xaml'), ' (?:Text|Content|ToolTip|AutomationProperties\.Name)="([^"{]+)"') | ForEach-Object { [Net.WebUtility]::HtmlDecode($_.Groups[1].Value) })
foreach ($f in 'Account.cs', 'Finestra.cs', 'Importatore.cs', 'ArchivioZip.cs', 'Takeout.cs', 'Telefono.cs', 'SceltaCartella.cs') {
    $usati += [regex]::Matches((Read-Testo $f), '\bT\("((?:[^"\\]|\\.)*)"\)') | ForEach-Object { $_.Groups[1].Value.Replace('\"', '"') }
}
$mancano = @($usati | Sort-Object -Unique -CaseSensitive | Where-Object { $tradotti -cnotcontains $_ -and $uguali -cnotcontains $_ })
$inutili = @($tradotti | Where-Object { $usati -cnotcontains $_ })
"testi $(@($tradotti).Count), senza inglese $($mancano.Count), mai usati $($inutili.Count)"
if ($mancano.Count + $inutili.Count) { throw "Senza inglese: $($mancano -join ' | '). Mai usati: $($inutili -join ' | ')" }
