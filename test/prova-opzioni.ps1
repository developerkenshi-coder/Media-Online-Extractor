# Opzioni di download, impostazioni, tema, lingua, avviso di versione nuova, con il motore finto.
param([string]$Lavoro)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\guida.ps1"
$exe = Join-Path $PSScriptRoot '..\uscita\prova.exe'
$dati = Join-Path $env:LOCALAPPDATA 'Media Online Extractor Prova'
if (Test-Path $dati) { Remove-Item -Recurse -Force $dati }
$script:foto = Join-Path $Lavoro 'foto-opzioni'
New-Item -ItemType Directory -Force $script:foto, "$Lavoro\vuota" | Out-Null
$env:FINTO_TRACCIA = Join-Path $Lavoro 'argomenti-opzioni.txt'
$env:FINTO_SCENARIO = ''
$env:FINTO_FOTO = Join-Path $Lavoro 'richiesta-foto.txt'
$env:FINTO_DOWNLOAD = "$Lavoro\vuota"
[IO.File]::WriteAllText("$Lavoro\rilascio.json", '{"tag_name":"v9.8.7"}')
$env:FINTO_AGGIORNAMENTO = ([Uri]"$Lavoro\rilascio.json").AbsoluteUri
$dest = Join-Path $Lavoro 'opzioni'
$registro = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
function Resize-Prova($l, $a) { $script:win.GetCurrentPattern([Windows.Automation.TransformPattern]::Pattern).Resize($l, $a); Start-Sleep -Milliseconds 500 }

Start-Prova $exe
try {
    Wait-Per { Get-El UpdateLink }
    Assert-Uguale 'versione nuova' (Get-El UpdateLink).Current.Name 'Nuova versione 9.8.7: scaricala'
    Set-Testo Email 'nome@google.com'; Wait-Per { -not (Get-El Password) } 15
    'ok: dominio aziendale di Google riconosciuto dal DNS'

    Connect-Account 'mario@example.com'
    Set-Testo Destination $dest
    Invoke-El OptionsButton; Wait-Per { Get-El OptType }
    Wait-Per { -not (Get-Testo OptBusy) }
    Save-Foto 'o1-opzioni'
    Set-Testo OptFrom '31/12/2025'; Set-Testo OptTo '1/1/2025'; Invoke-El OptOk
    Assert-Uguale 'date rovesciate' (Get-Testo OptError) 'La prima data viene dopo la seconda.'
    Set-Testo OptTo 'domani'; Invoke-El OptOk
    Assert-Uguale 'data incomprensibile' ((Get-Testo OptError) -like 'Scrivi le date così: *') 'True'
    Set-Testo OptFrom '1/2/2025'; Set-Testo OptTo '31/12/2025'
    Switch-Nome 'Tutta la libreria personale'; Invoke-El OptOk
    Assert-Uguale 'nessuna fonte' (Get-Testo OptError) 'Scegli da dove scaricare.'
    Select-Voce OptType 'Solo foto'
    Switch-Nome 'Album Vacanze à €'; Switch-Nome 'Libreria condivisa'
    Save-Foto 'o2-opzioni-scelte'
    Invoke-El OptOk
    Wait-Per { (Get-Testo CountTotal) -eq '50' }
    Assert-Uguale 'riassunto' (Get-Testo OptionsSummary) 'Solo foto, dal 01/02/2025, al 31/12/2025, Libreria condivisa, Album Vacanze à €'
    Wait-Per { (Get-El StartButton).Current.IsEnabled -and (Get-Testo CountVideos) -eq 'n.d.' }
    Assert-Uguale 'pulsante' (Get-El StartButton).Current.Name 'Scarica'
    Save-Foto 'o3-riepilogo-filtrato'
    Resize-Prova 900 480; Save-Foto 'o4-finestra-minima'
    Resize-Prova 1400 900; Save-Foto 'o5-finestra-grande'
    Remove-Item $env:FINTO_TRACCIA
    Invoke-El StartButton
    Wait-Per { (Get-Testo ProgressTitle) -eq 'Tutto scaricato' } 40
    Assert-Uguale 'elementi' "$(Get-Testo ProgressCount) $(Get-Testo ProgressOf)" '50 elementi controllati su 50'
    Assert-Uguale 'file' ((Get-ChildItem $dest -Recurse -File | Group-Object { $_.Name.Substring(0, 3) } | Sort-Object Name | ForEach-Object { "$($_.Name) $($_.Count)" }) -join ', ') 'ALB 20, LIB 30'
    $riga = Get-Content $env:FINTO_TRACCIA -Encoding UTF8 | Select-Object -Last 1
    $filtri = "--directory|$dest|--skip-videos|--skip-created-before|2025-02-01|--skip-created-after|2026-01-01|--set-exif-datetime"
    Assert-Uguale 'argomenti del motore' ($riga.Substring($riga.IndexOf('--username'))) "--username|mario@example.com|--library=SharedSync-1234-ABCD|$filtri|--username|mario@example.com|--album=Vacanze à €|$filtri"

    # --- impostazioni
    Invoke-El SettingsButton; Wait-Per { Get-El SetTheme }
    Assert-Uguale 'sezione per donare' (Get-El SetDonate).Current.Name 'Dona su Ko-fi'
    Start-Sleep -Milliseconds 300; Save-Foto 'o5-impostazioni'
    # alla dimensione minima il riquadro scorre, non si taglia
    $misure = $script:win.GetCurrentPattern([Windows.Automation.TransformPattern]::Pattern); $r = $script:win.Current.BoundingRectangle
    $misure.Resize(900, 480); Start-Sleep -Milliseconds 400
    $c = $script:win.FindFirst('Descendants', (New-Object Windows.Automation.PropertyCondition($A::AutomationIdProperty, 'SetClose')))
    $c.SetFocus(); Start-Sleep -Milliseconds 400; Save-Foto 'o5-impostazioni-minima'
    Assert-Uguale 'Fatto raggiungibile' $c.Current.IsOffscreen 'False'
    $misure.Resize($r.Width, $r.Height); Start-Sleep -Milliseconds 400
    Switch-El SetStartup
    Assert-Uguale 'avvio con Windows' (Get-ItemProperty $registro).'Media Online Extractor Prova' "`"$((Resolve-Path $exe).Path)`" --background"
    Switch-El SetStartup
    Assert-Uguale 'avvio tolto' ([bool]((Get-Item $registro).Property -contains 'Media Online Extractor Prova')) 'False'
    Select-Voce SetTheme 'Scuro'; Start-Sleep -Milliseconds 300; Save-Foto 'o6-impostazioni-scure'
    Select-Voce SetLanguage 'English'
    Assert-Uguale 'nota lingua' (Get-Testo SetLanguageNote) 'La lingua cambia alla prossima apertura.'
    Invoke-El SetClose; Start-Sleep -Milliseconds 300; Save-Foto 'o7-fine-scura'
}
catch { Save-Foto 'o-errore'; throw }
finally { Stop-Prova }

# --- inglese e scuro, ricordati; poco spazio
$env:FINTO_SPAZIO = '1000000000'
Start-Prova $exe
try {
    Start-Sleep 1; Save-Foto 'o8-inglese'
    Assert-Uguale 'pulsante in inglese' (Get-El LoginButton).Current.Name 'Sign in'
    Set-Testo Email 'anna@example.com'; Set-Testo Password 'giusta'; Invoke-El LoginButton
    Wait-Per { Get-El Code }; Save-Foto 'o9-codice-inglese'; Set-Testo Code '123456'; Invoke-El CodeButton
    Wait-Per { (Get-Testo CountVideos) -eq '936' }
    Assert-Uguale 'numeri in inglese' (Get-Testo CountTotal) '12,480'
    Set-Testo Destination "$dest-en"
    Invoke-El StartButton; Wait-Per { Get-El SummaryError }
    Assert-Uguale 'poco spazio' (Get-Testo SummaryError) "There may not be enough space: about 81.4 GB are needed and the free space is 1.0 GB. Choose another disk, or press again to continue anyway."
    Save-Foto 'o10-spazio-inglese'
    Invoke-El OptionsButton; Wait-Per { Get-El OptType }; Wait-Per { -not (Get-Testo OptBusy) }; Save-Foto 'o11-opzioni-inglese'; Invoke-El OptCancel
    Invoke-El StartButton; Wait-Per { (Get-Testo ProgressTitle) -eq 'All downloaded' } 40
    'ok: seconda pressione, scarica lo stesso'
    Open-Chiusura; Save-Foto 'o12-chiusura-inglese'; Invoke-El CloseCancel
}
catch { Save-Foto 'o-errore'; throw }
finally { Stop-Prova }
