; Builds LocalTranslator-Setup.exe. release.sh passes FILES and OUT.
Unicode true
!include MUI2.nsh
Name "Local Translator"
OutFile "${OUT}"
InstallDir "$LOCALAPPDATA\Programs\Local Translator"
RequestExecutionLevel user
SetCompressor /SOLID lzma
!define UNINST "Software\Microsoft\Windows\CurrentVersion\Uninstall\LocalTranslator"
!define RUN "Software\Microsoft\Windows\CurrentVersion\Run"

!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_RUN "$INSTDIR\LocalTranslator.exe"
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"

!macro CloseApp
  nsExec::Exec 'taskkill /f /im LocalTranslator.exe'
  nsExec::Exec 'taskkill /f /im local-translator-cli.exe'
  Sleep 500
!macroend

Section "Local Translator"
  SectionIn RO
  !insertmacro CloseApp
  SetOutPath "$INSTDIR"
  File "${FILES}/LocalTranslator.exe"
  File "${FILES}/local-translator-cli.exe"
  File "${FILES}/LICENSE"
  File "${FILES}/THIRD_PARTY_LICENSES.txt"
  File "${FILES}/source.zip"
  CreateShortcut "$SMPROGRAMS\Local Translator.lnk" "$INSTDIR\LocalTranslator.exe"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  WriteRegStr HKCU "${UNINST}" "DisplayName" "Local Translator"
  WriteRegStr HKCU "${UNINST}" "DisplayIcon" "$INSTDIR\LocalTranslator.exe"
  WriteRegStr HKCU "${UNINST}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
SectionEnd

Section "Start with Windows"
  WriteRegStr HKCU "${RUN}" "LocalTranslator" '"$INSTDIR\LocalTranslator.exe"'
SectionEnd

Section "Uninstall"
  !insertmacro CloseApp
  Delete "$INSTDIR\LocalTranslator.exe"
  Delete "$INSTDIR\local-translator-cli.exe"
  Delete "$INSTDIR\LICENSE"
  Delete "$INSTDIR\THIRD_PARTY_LICENSES.txt"
  Delete "$INSTDIR\source.zip"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\Local Translator.lnk"
  DeleteRegKey HKCU "${UNINST}"
  DeleteRegValue HKCU "${RUN}" "LocalTranslator"
  DeleteRegKey HKCU "Software\LocalTranslator"
SectionEnd
