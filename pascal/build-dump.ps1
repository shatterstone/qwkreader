# Builds the qwkdump console tool with Free Pascal (installed in D:\lazarus).
$root = $PSScriptRoot
$fpc = 'D:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe'
New-Item -ItemType Directory -Force "$root\qwkdump\lib", "$root\qwkdump\bin" | Out-Null
& $fpc '-Mdelphi' '-O2' '-FcUTF8' "-Fu$root\core" "-FU$root\qwkdump\lib" "-FE$root\qwkdump\bin" '-vew' "$root\qwkdump\qwkdump.lpr" 2>&1 |
    Where-Object { $_ -notmatch 'generics\.(collections|dictionaries)' }
exit $LASTEXITCODE
