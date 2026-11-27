# Runs the .NET SDK installed on D: with all caches kept off the C: drive.
# Usage:  .\dn.ps1 build
#         .\dn.ps1 run --project src\QwkReader.App -- E:\multimail\cavebbs.qwk
# (Uses $args rather than a param block so flags like -c and -v pass straight through.)

$env:DOTNET_ROOT                  = 'D:\dotnet'
$env:PATH                         = "D:\dotnet;$env:PATH"
$env:NUGET_PACKAGES               = 'D:\dotnet\nuget-packages'
$env:NUGET_HTTP_CACHE_PATH        = 'D:\dotnet\nuget-http-cache'
$env:NUGET_PLUGINS_CACHE_PATH     = 'D:\dotnet\nuget-plugins-cache'
$env:DOTNET_CLI_TELEMETRY_OPTOUT  = '1'
$env:DOTNET_NOLOGO                = '1'
$env:DOTNET_SKIP_FIRST_TIME_EXPERIENCE = '1'

& 'D:\dotnet\dotnet.exe' @args
exit $LASTEXITCODE
