# QwkReader - Copyright (C) 2026 tmccomb - SPDX-License-Identifier: GPL-3.0-or-later
# Builds the Windows release archive: dist\qwkreader-<version>-win64.zip
# The version comes from AppVersion in app\appconfig.pas.
# Finds lazbuild.exe via -Lazbuild, the LAZBUILD environment variable, PATH, or the usual Lazarus folders.
param([string]$Lazbuild = $env:LAZBUILD)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot

$version = (Select-String -Path "$root\app\appconfig.pas" -Pattern "AppVersion = '([^']+)'").Matches[0].Groups[1].Value
if (-not $version) { throw 'AppVersion not found in app\appconfig.pas' }

if (-not $Lazbuild) { $Lazbuild = (Get-Command lazbuild.exe -ErrorAction SilentlyContinue).Source }
if (-not $Lazbuild) {
    $Lazbuild = @('C:\lazarus', 'D:\lazarus', "$env:LOCALAPPDATA\Programs\lazarus") |
        ForEach-Object { Join-Path $_ 'lazbuild.exe' } | Where-Object { Test-Path $_ } | Select-Object -First 1
}
if (-not $Lazbuild) { throw 'lazbuild.exe not found. Install Lazarus, or pass -Lazbuild <path>.' }
$lazdir = Split-Path $Lazbuild

Write-Host "QwkReader $version - building with $Lazbuild"
& $Lazbuild "--lazarusdir=$lazdir" -B "$root\app\qwkreader.lpi" | Select-String 'Error|Fatal|Linking'
if ($LASTEXITCODE) { throw "lazbuild failed ($LASTEXITCODE)" }
& "$root\build-dump.ps1" | Out-Null
if ($LASTEXITCODE) { throw "qwkdump build failed ($LASTEXITCODE)" }

$name = "qwkreader-$version-win64"
$stage = Join-Path $root "dist\$name"
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Force $stage | Out-Null
Copy-Item "$root\app\bin\qwkreader.exe", "$root\qwkdump\bin\qwkdump.exe" $stage
$license = (Get-Content "$root\LICENSE" -Raw) -replace "\r?\n", "`r`n"
[IO.File]::WriteAllText("$stage\LICENSE.txt", $license, (New-Object Text.UTF8Encoding $false))
$readme = (Get-Content "$root\packaging\README.txt" -Raw).Replace('{VERSION}', $version) -replace "\r?\n", "`r`n"
[IO.File]::WriteAllText("$stage\README.txt", $readme, (New-Object Text.UTF8Encoding $false))

# FILE_ID.DIZ: the description BBS software shows for an uploaded file. Classic rules:
# plain ASCII, at most 10 lines of at most 45 characters, CR/LF line endings.
$diz = (Get-Content "$root\packaging\FILE_ID.DIZ" -Raw).Replace('{VERSION}', $version).TrimEnd() -split "\r?\n"
if ($diz.Count -gt 10) { throw "FILE_ID.DIZ has $($diz.Count) lines; the limit is 10" }
foreach ($line in $diz) {
    if ($line.Length -gt 45) { throw "FILE_ID.DIZ line is $($line.Length) characters (limit 45): $line" }
    if ($line -match '[^\x20-\x7E]') { throw "FILE_ID.DIZ must be plain ASCII: $line" }
}
[IO.File]::WriteAllText("$stage\FILE_ID.DIZ", ($diz -join "`r`n") + "`r`n", [Text.Encoding]::ASCII)

$zip = Join-Path $root "dist\$name.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
# Flat zip (no folder inside), so BBS software finds FILE_ID.DIZ at the top level.
# Entries are added one by one: PowerShell 5's zip helpers write '\' paths, which unzip dislikes.
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$fs = [IO.File]::Open($zip, [IO.FileMode]::CreateNew)
$za = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
foreach ($entry in 'FILE_ID.DIZ', 'README.txt', 'qwkreader.exe', 'qwkdump.exe', 'LICENSE.txt') {
    [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, (Join-Path $stage $entry), $entry, [IO.Compression.CompressionLevel]::Optimal)
}
$za.Dispose(); $fs.Dispose()
Write-Host ("Wrote {0} ({1:N1} MB)" -f $zip, ((Get-Item $zip).Length / 1MB))

# SHA-256 checksum, in the same "hash  filename" format as sha256sum, to publish next to the zip.
$hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
[IO.File]::WriteAllText("$zip.sha256", "$hash  $name.zip`n", [Text.Encoding]::ASCII)
Write-Host "Wrote $zip.sha256 ($hash)"
