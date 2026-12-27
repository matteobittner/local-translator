# Installs the finished setup program, starts the app, takes pictures of its
# windows and uninstalls it. Used by GitHub; do not run it where the app is in use.
$ErrorActionPreference = 'Stop'
$dir = "$env:LOCALAPPDATA\Programs\Local Translator"
function Assert($ok, $what) { if (-not $ok) { throw "Failed: $what" }; Write-Host "ok: $what" }

Start-Process "$PSScriptRoot\..\dist\LocalTranslator-Setup.exe" '/S' -Wait
Assert (Test-Path "$dir\LocalTranslator.exe") 'installed'
Assert (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run').LocalTranslator 'starts with Windows'
$languages = & "$dir\local-translator-cli.exe" languages | ConvertFrom-Json
Assert ($languages.Count -eq 39) 'knows 39 languages'

$app = Start-Process "$dir\LocalTranslator.exe" -PassThru
Start-Sleep 10
Assert (-not $app.HasExited) 'app keeps running'
Stop-Process $app

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$types = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes("$dir\LocalTranslator.exe")) # LoadFrom would lock it
# GitHub's computers have no loudspeaker, so the app speaks into memory here.
$speaker = $types.GetType('Speaker')
$sound = [Activator]::CreateInstance([Type]::GetTypeFromProgID('SAPI.SpMemoryStream'))
$voice = [Activator]::CreateInstance([Type]::GetTypeFromProgID('SAPI.SpVoice'))
$voice.AudioOutputStream = $sound
$speaker.GetField('voice', [Reflection.BindingFlags]'NonPublic,Static').SetValue($null, $voice)
Assert (-not $speaker.GetMethod('Speak').Invoke($null, @('x', 'xx'))) 'notices a missing voice'
Assert ($speaker.GetMethod('Speak').Invoke($null, @('Good morning', 'en'))) 'finds an English voice'
Assert ($voice.WaitUntilDone(20000)) 'finishes reading aloud'
Assert ($sound.GetData().Length -gt 10000) 'reads aloud'
$pictures = New-Item -ItemType Directory -Force "$PSScriptRoot\..\screenshots"
$form = [Activator]::CreateInstance($types.GetType('SetupForm'))
$form.Show()
foreach ($step in 1..4) {
    $show = $form.GetType().GetMethod('ShowStep', [Reflection.BindingFlags]'NonPublic,Instance')
    $show.Invoke($form, @([Enum]::ToObject($show.GetParameters()[0].ParameterType, $step)))
    [Windows.Forms.Application]::DoEvents()
    $picture = New-Object Drawing.Bitmap $form.Width, $form.Height
    $form.DrawToBitmap($picture, (New-Object Drawing.Rectangle 0, 0, $form.Width, $form.Height))
    $picture.Save("$pictures\setup-$step.png")
}
$form.Dispose()
Assert ((Get-ChildItem $pictures).Count -ge 4) 'windows can be drawn'

Start-Process "$dir\Uninstall.exe" '/S', "_?=$dir" -Wait
Assert (-not (Test-Path "$dir\LocalTranslator.exe")) 'uninstalled'
