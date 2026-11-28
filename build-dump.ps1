# QwkReader - Copyright (C) 2026 tmccomb - SPDX-License-Identifier: GPL-3.0-or-later
# Builds the qwkdump command-line tool with Free Pascal (Windows).
# Finds fpc.exe via the FPC environment variable, then PATH, then the usual Lazarus install folders.
$root = $PSScriptRoot

$fpc = $env:FPC
if (-not $fpc) { $fpc = (Get-Command fpc.exe -ErrorAction SilentlyContinue).Source }
if (-not $fpc) {
    $fpc = @('C:\lazarus', 'D:\lazarus', "$env:LOCALAPPDATA\Programs\lazarus") |
        ForEach-Object { Get-ChildItem "$_\fpc\*\bin\x86_64-win64\fpc.exe" -ErrorAction SilentlyContinue } |
        Select-Object -First 1 -ExpandProperty FullName
}
if (-not $fpc) { Write-Error 'fpc.exe not found. Install Lazarus, or set $env:FPC to the path of fpc.exe.'; exit 1 }

New-Item -ItemType Directory -Force "$root\qwkdump\lib", "$root\qwkdump\bin" | Out-Null
& $fpc '-Mdelphi' '-O2' '-FcUTF8' "-Fu$root\core" "-FU$root\qwkdump\lib" "-FE$root\qwkdump\bin" '-vew' "$root\qwkdump\qwkdump.lpr" 2>&1 |
    Where-Object { $_ -notmatch 'generics\.(collections|dictionaries)' }
exit $LASTEXITCODE
