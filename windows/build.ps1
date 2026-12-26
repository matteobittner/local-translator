# Baut die Windows-App nach %LOCALAPPDATA%\Programs\Local Translator.
# Braucht nur Go; der C#-Compiler gehoert zu Windows.
$ErrorActionPreference = 'Stop'
$out = Join-Path $env:LOCALAPPDATA 'Programs\Local Translator'
$fw = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
New-Item -ItemType Directory -Force $out | Out-Null
Copy-Item "$PSScriptRoot\..\LICENSE", "$PSScriptRoot\..\THIRD_PARTY_LICENSES.txt" $out

Push-Location (Split-Path $PSScriptRoot)
try {
    go build -trimpath '-ldflags=-s -w' -o "$out\local-translator-cli.exe" .
    if ($LASTEXITCODE) { throw 'go build ist fehlgeschlagen. Laeuft die App noch?' }
} finally { Pop-Location }

& "$fw\csc.exe" /nologo /codepage:65001 /optimize /target:winexe "/out:$out\LocalTranslator.exe" `
    "/win32manifest:$PSScriptRoot\app.manifest" "/lib:$fw\WPF" `
    /r:UIAutomationClient.dll /r:UIAutomationTypes.dll /r:WindowsBase.dll /r:System.Web.Extensions.dll `
    "$PSScriptRoot\*.cs"
if ($LASTEXITCODE) { throw 'Der C#-Compiler meldet Fehler. Laeuft die App noch?' }
Write-Host "Fertig: $out\LocalTranslator.exe"
