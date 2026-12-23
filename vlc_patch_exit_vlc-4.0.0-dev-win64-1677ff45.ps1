$ErrorActionPreference = "Stop"

# Datei und Backup
$p = "C:\Program Files\VideoLAN\VLC\plugins\gui\libqt_plugin.dll"
$backup = "$p.original"
$offset = 0x34682

# vlc-4.0.0-dev-win64-1677ff45
# https://artifacts.videolan.org/vlc/nightly-win64/20261223-0426/vlc-4.0.0-dev-win64-1677ff45.exe
# Erwarteter SHA256 der unveränderten DLL
$expectedHash = "411813BE9B3271B82822D09997195B6C65A2226965A097966DA34AF331FF7A80"

# DLL laden
if (-not (Test-Path $p)) {
    throw "DLL nicht gefunden: $p"
}

$b = [IO.File]::ReadAllBytes($p)

# SHA256 prüfen (PowerShell 5 kompatibel)
$sha = [Security.Cryptography.SHA256]::Create()
try {
    $h = ([BitConverter]::ToString(
        $sha.ComputeHash($b)
    )).Replace("-", "")
}
finally {
    $sha.Dispose()
}

if ($h -ne $expectedHash) {
    throw "SHA256 stimmt nicht – Abbruch. Gefunden: $h"
}

Write-Host "SHA256 stimmt überein." -ForegroundColor Green

# Originalbytes prüfen
$expected = [byte[]](0x41,0xB8,0xFF,0xFF,0xFF,0xFF)
$actual = $b[$offset..($offset + 5)]

$actualHex = ([BitConverter]::ToString($actual)).Replace("-", "")
$expectedHex = ([BitConverter]::ToString($expected)).Replace("-", "")

if ($actualHex -ne $expectedHex) {
    throw "Originalbytes stimmen nicht – Abbruch. Gefunden: $actualHex"
}

Write-Host "Originalbytes stimmen überein." -ForegroundColor Green

# Backup darf nicht überschrieben werden
if (Test-Path $backup) {
    #throw "Backup existiert bereits: $backup"
    Write-Host "Backup existiert bereits: $backup"
}
else {

    Copy-Item -LiteralPath $p -Destination $backup
}

# Patch: INFINITE (-1) auf 1000 ms ändern
$fs = [IO.File]::Open(
    $p,
    [IO.FileMode]::Open,
    [IO.FileAccess]::Write,
    [IO.FileShare]::None
)

try {
    $fs.Position = $offset + 2
    $patch = [byte[]](0xE8,0x03,0x00,0x00)
    $fs.Write($patch, 0, $patch.Length)
    $fs.Flush()
}
finally {
    $fs.Dispose()
}

# Ergebnis prüfen
$patched = [IO.File]::ReadAllBytes($p)
$newBytes = [BitConverter]::ToString($patched, $offset, 6)

Write-Host ""
Write-Host "Patch erfolgreich geschrieben." -ForegroundColor Green
Write-Host "Neue Bytes: $newBytes"
Write-Host "Backup: $backup"
