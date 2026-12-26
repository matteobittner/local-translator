# Builds the Windows app into %LOCALAPPDATA%\Programs\Local Translator.
# Needs only Go; the C# compiler is part of Windows.
$ErrorActionPreference = 'Stop'
$out = Join-Path $env:LOCALAPPDATA 'Programs\Local Translator'
$fw = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319'
New-Item -ItemType Directory -Force $out | Out-Null
Copy-Item "$PSScriptRoot\..\LICENSE", "$PSScriptRoot\..\THIRD_PARTY_LICENSES.txt" $out

Push-Location (Split-Path $PSScriptRoot)
try {
    go build -trimpath '-ldflags=-s -w' -o "$out\local-translator-cli.exe" .
    if ($LASTEXITCODE) { throw 'go build failed. Is the app still running?' }
} finally { Pop-Location }

& "$fw\csc.exe" /nologo /codepage:65001 /optimize /target:winexe "/out:$out\LocalTranslator.exe" `
    "/win32manifest:$PSScriptRoot\app.manifest" "/lib:$fw\WPF" `
    /r:UIAutomationClient.dll /r:UIAutomationTypes.dll /r:WindowsBase.dll /r:System.Web.Extensions.dll `
    "$PSScriptRoot\*.cs"
if ($LASTEXITCODE) { throw 'The C# compiler reported errors. Is the app still running?' }
Write-Host "Done: $out\LocalTranslator.exe"
