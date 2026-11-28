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

$zip = Join-Path $root "dist\$name.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
# Entries are added one by one with '/' paths: PowerShell 5's zip helpers write '\', which unzip dislikes.
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$fs = [IO.File]::Open($zip, [IO.FileMode]::CreateNew)
$za = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
foreach ($file in Get-ChildItem $stage -File) {
    [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $file.FullName, "$name/$($file.Name)", [IO.Compression.CompressionLevel]::Optimal)
}
$za.Dispose(); $fs.Dispose()
Write-Host ("Wrote {0} ({1:N1} MB)" -f $zip, ((Get-Item $zip).Length / 1MB))
