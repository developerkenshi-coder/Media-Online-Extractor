# Sicurezza: sessione cifrata a motore fermo, motore protetto, password mai a un altro programma, DLL estranee ignorate.
param([string]$Lavoro)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\guida.ps1"
$uscita = (Resolve-Path (Join-Path $PSScriptRoot '..\uscita')).Path
$exe = "$uscita\prova.exe"
$dati = Join-Path $env:LOCALAPPDATA 'Media Online Extractor Prova'
if (Test-Path $dati) { Remove-Item -Recurse -Force $dati }
$script:foto = Join-Path $Lavoro 'foto-sicurezza'
New-Item -ItemType Directory -Force $script:foto | Out-Null
$env:FINTO_TRACCIA = Join-Path $Lavoro 'argomenti-sicurezza.txt'
$env:FINTO_SCENARIO = ''
$env:FINTO_FOTO = Join-Path $Lavoro 'richiesta-foto.txt'
function Get-Sessione { (Get-ChildItem $dati -Filter 'account1*' | ForEach-Object Name) -join ', ' }
function Wait-Cifrata { Wait-Per { (Get-Sessione) -eq 'account1.dat' } 10 }

Start-Prova $exe
try {
    Connect-Account 'mario@example.com'
    Wait-Cifrata; 'ok: motore fermo, sessione solo cifrata con il programma aperto'
    $motore = (Get-ChildItem "$dati\motore-*\icloudpd.exe").FullName
    foreach ($colpo in { Move-Item $motore "$motore.via" }, { [IO.File]::WriteAllText($motore, 'x') }, { Remove-Item $motore -Force }) {
        $riuscito = $true; try { & $colpo } catch { $riuscito = $false }
        Assert-Uguale "motore cambiato con $colpo" $riuscito 'False'
    }
    $acl = Get-Acl $dati
    $chi = ($acl.Access | ForEach-Object { $_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value } | Sort-Object -Unique) -join ', '
    Assert-Uguale 'accesso ai dati' "$($acl.AreAccessRulesProtected): $chi" "True: $((@('S-1-5-18', 'S-1-5-32-544', [Security.Principal.WindowsIdentity]::GetCurrent().User.Value) | Sort-Object) -join ', ')"
    $moduli = (Get-Process -Id $script:proc.Id).Modules | ForEach-Object FileName

    # la sessione sparisce: se il programma avesse ancora la password la userebbe senza chiedere
    Remove-Item "$dati\account1.dat"
    Set-Testo Destination "$Lavoro\sicurezza"; Invoke-El StartButton
    Wait-Per { (Get-El LoginError) -and (Get-Testo LoginError) }
    Assert-Uguale 'password dimenticata dopo l''accesso' (Get-Testo LoginError) 'La sessione Apple è scaduta. Scrivi di nuovo la password.'

    # chiusura brusca a metà download
    Connect-Account 'mario@example.com'
    Switch-El Remember; Invoke-El StartButton
    Wait-Per { (Get-Testo ProgressCount) -as [int] -gt 20 }
    $script:proc.Kill(); $script:proc.WaitForExit()
}
catch { Save-Foto 's-errore'; throw }
Start-Prova $exe
try {
    Wait-Per { (Get-Testo ProgressTitle) -eq 'Tutto scaricato' } 40
    Wait-Cifrata; 'ok: dopo la chiusura brusca riprende senza password e la sessione torna cifrata'
    Assert-Uguale 'cartelle del motore dopo la chiusura brusca' @(Get-ChildItem "$dati\motore-*").Count '1'
    Invoke-El SideAction; Wait-Per { (Get-Elenco) -like 'Nuovo account*' }
}
catch { Save-Foto 's-errore'; throw }
finally { Stop-Prova }
Assert-Uguale 'sessione dopo l''uscita' (Get-Sessione) ''
Get-Residui

# --- un altro programma prende la porta del motore
$env:FINTO_SCENARIO = 'intruso'
$env:FINTO_INTRUSO = Join-Path $Lavoro 'intruso'
Remove-Item "$env:FINTO_INTRUSO*"
$intruso = Start-Process "$uscita\motore-finto.exe" '--intruso' -PassThru -WindowStyle Hidden
Start-Prova $exe
try {
    Set-Testo Email 'mario@example.com'; Set-Testo Password 'giusta'; Invoke-El LoginButton
    Wait-Per { (Get-El LoginError) -and (Get-Testo LoginError) }
    Save-Foto 's1-intruso'
    Assert-Uguale 'intruso' (Get-Testo LoginError) 'Un altro programma risponde al posto del motore di download: la password non è stata inviata. Chiudilo e riprova.'
    Assert-Uguale 'intruso attivo, password rubata' "$(Test-Path "$env:FINTO_INTRUSO.attivo"), $(Test-Path "$env:FINTO_INTRUSO.password")" 'True, False'
}
finally { Stop-Prova; $intruso.Kill() }

# --- accanto all'exe, una copia di ogni DLL di Windows che il programma usa
$env:FINTO_SCENARIO = ''
$trappola = Join-Path $Lavoro 'trappola'
New-Item -ItemType Directory -Force $trappola | Out-Null
Copy-Item $exe $trappola
$moduli | Where-Object { $_ -like "$env:WINDIR\System32\*.dll" } | ForEach-Object { Copy-Item $_ $trappola }
"DLL accanto all'exe -> $(@(Get-ChildItem $trappola -Filter *.dll).Count)"
Start-Prova "$trappola\prova.exe"
try {
    Connect-Account 'mario@example.com'
    Assert-Uguale 'DLL caricate da li' (((Get-Process -Id $script:proc.Id).Modules | Where-Object { $_.FileName -like "$trappola\*.dll" } | ForEach-Object ModuleName) -join ', ') ''
}
finally { Stop-Prova }
