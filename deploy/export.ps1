<#
.SYNOPSIS
    Packt PatchPost samt deinen Daten in eine Datei für den Umzug auf einen Server.

.DESCRIPTION
    Das Paket enthält:
      - den Code (genau so, wie er gerade in diesem Ordner liegt)
      - deine .env (Bot-Token und Einstellungen)
      - eine Kopie der Datenbank (alle Abos und schon gepostete Meldungen)
      - deploy/install.sh für den Server

    Die Datenbank wird über SQLite kopiert, das geht auch, während der Bot läuft.

    ACHTUNG: Das Paket enthält deinen Bot-Token! Nicht teilen, nicht hochladen,
    nach dem Umzug löschen.

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File deploy\export.ps1
#>
param(
    [string]$Out = "patchpost-export.tar.gz"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

if (-not [System.IO.Path]::IsPathRooted($Out)) { $Out = Join-Path $root $Out }

# Python finden: bevorzugt die Projektumgebung
$python = Join-Path $root ".venv\Scripts\python.exe"
if (-not (Test-Path $python)) { $python = "python" }

$staging = Join-Path $env:TEMP ("patchpost-export-" + [guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Path $staging | Out-Null

try {
    Write-Host "==> Code kopieren"
    New-Item -ItemType Directory -Path (Join-Path $staging "patchpost"), (Join-Path $staging "deploy") | Out-Null
    Copy-Item "patchpost\*.py" (Join-Path $staging "patchpost")
    Copy-Item "deploy\install.sh" (Join-Path $staging "deploy")
    foreach ($f in "requirements.txt", "README.md", "LICENSE", ".env.example") {
        if (Test-Path $f) { Copy-Item $f $staging }
    }

    Write-Host "==> Einstellungen (.env)"
    if (Test-Path ".env") {
        Copy-Item ".env" $staging
    } else {
        Write-Warning "Keine .env gefunden - auf dem Server musst du den Token dann selbst eintragen."
    }

    Write-Host "==> Datenbank sichern"
    $dbPath = "patchpost.db"
    if (Test-Path ".env") {
        $line = Select-String -Path ".env" -Pattern '^\s*DB_PATH\s*=\s*(.+?)\s*$' | Select-Object -First 1
        if ($line) { $dbPath = $line.Matches[0].Groups[1].Value.Trim('"', "'") }
    }
    if (Test-Path $dbPath) {
        $snapshot = Join-Path $staging "patchpost.db"
        # SQLite-Backup statt Datei-Kopie: liefert einen sauberen Stand, auch wenn der Bot gerade schreibt
        & $python -c "import sqlite3,sys; s=sqlite3.connect(sys.argv[1]); d=sqlite3.connect(sys.argv[2]); s.backup(d); d.close(); s.close(); print('    Abos:', sqlite3.connect(sys.argv[2]).execute('select count(*) from subscriptions').fetchone()[0])" $dbPath $snapshot
        if ($LASTEXITCODE -ne 0) { throw "Datenbank konnte nicht gesichert werden." }
    } else {
        Write-Warning "Keine Datenbank ($dbPath) gefunden - auf dem Server startest du ohne Abos."
    }

    Write-Host "==> Paket erstellen"
    if (Test-Path $Out) { Remove-Item $Out -Force }
    # Windows-eigenes tar (nicht das aus Git, das versteht "C:\" nicht)
    & "$env:SystemRoot\System32\tar.exe" -czf $Out -C $staging .
    if ($LASTEXITCODE -ne 0) { throw "tar ist fehlgeschlagen." }
}
finally {
    Remove-Item -Recurse -Force $staging -ErrorAction SilentlyContinue
}

$size = "{0:N0} KB" -f ((Get-Item $Out).Length / 1KB)
Write-Host ""
Write-Host "Fertig: $Out ($size)" -ForegroundColor Green
Write-Host "ACHTUNG: Die Datei enthaelt deinen Bot-Token. Nicht teilen und nach dem Umzug loeschen." -ForegroundColor Yellow
Write-Host ""
Write-Host "Naechste Schritte (siehe README, Abschnitt 'Umzug auf einen Ubuntu-Server'):"
Write-Host "  1. Bot hier beenden (Strg+C im Bot-Fenster)"
Write-Host "  2. scp `"$Out`" BENUTZER@SERVER:~/"
Write-Host "  3. Auf dem Server:"
Write-Host "       mkdir -p ~/patchpost-export && tar -xzf ~/patchpost-export.tar.gz -C ~/patchpost-export"
Write-Host "       sudo bash ~/patchpost-export/deploy/install.sh"
