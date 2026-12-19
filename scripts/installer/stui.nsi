; stui.nsi — NSIS installer for Stui (Windows)
;
; Requirements (see https://github.com/selfactor/stui/issues/1983):
;   - Install stui.exe and codew.exe side-by-side (single binary, no stui-tui.exe)
;   - Default to %LOCALAPPDATA%\Programs\Stui\bin
;   - Add install dir to current-user PATH
;   - Uninstaller removes the PATH entry
;   - Install stui.bat and a current-user Start Menu shortcut (#1854)
;   - Uninstaller removes the launcher and shortcut
;
; Usage:
;   1. Place the binaries next to this script (stui.bat is already here):
;        stui.exe
;        codew.exe
;   2. Build:
;        makensis /DVERSION=1.2.3 stui.nsi
;   3. Output: StuiSetup.exe (in current directory)

;--------------------------------
; Includes
;--------------------------------
!include "MUI2.nsh"
!include "FileFunc.nsh"

;--------------------------------
; General
;--------------------------------
!ifndef VERSION
  !define VERSION "0.0.0"
!endif

!define PRODUCT_NAME "Stui"
!define PRODUCT_PUBLISHER "Hmbown"
!define PRODUCT_WEB_SITE "https://github.com/selfactor/stui"

Name "${PRODUCT_NAME} ${VERSION}"
OutFile "StuiSetup.exe"
InstallDir "$LOCALAPPDATA\Programs\Stui"
RequestExecutionLevel user
BrandingText "${PRODUCT_NAME} Installer"

;--------------------------------
; Interface Settings
;--------------------------------
!define MUI_ABORTWARNING
!define MUI_ICON "${NSISDIR}\Contrib\Graphics\Icons\modern-install.ico"
!define MUI_UNICON "${NSISDIR}\Contrib\Graphics\Icons\modern-uninstall.ico"

;--------------------------------
; Pages
;--------------------------------
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_LICENSE "..\..\LICENSE"
!ifdef COMPILED_HOST
!insertmacro MUI_PAGE_COMPONENTS
!endif
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

;--------------------------------
; Languages
;--------------------------------
!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "SimpChinese"

;--------------------------------
; Installer Sections
;--------------------------------
!macro ReadInstallOwner
  StrCpy $1 ""
  ClearErrors
  FileOpen $0 "$INSTDIR\.stui-install" r
  ${IfNot} ${Errors}
    FileRead $0 $1
    FileClose $0
  ${EndIf}
!macroend

Section "Install" SecInstall
  ${If} ${FileExists} "$INSTDIR\stui-notices"
    !insertmacro ReadInstallOwner
    ReadRegStr $0 HKCU "Software\${PRODUCT_NAME}" "NoticesDir"
    ${If} $0 != "$INSTDIR\stui-notices"
    ${OrIf} $1 != "Stui"
      IfSilent +2
        MessageBox MB_ICONSTOP|MB_OK "The release notices destination already exists. Choose another installation directory."
      SetErrorLevel 1
      Abort
    ${EndIf}
  ${EndIf}
  SetOutPath "$INSTDIR"
  ClearErrors
  FileOpen $0 "$INSTDIR\.stui-install" w
  ${IfNot} ${Errors}
    FileWrite $0 "Stui"
    FileClose $0
  ${EndIf}
  ${If} ${Errors}
    DetailPrint "Could not write the Stui install ownership marker to $INSTDIR."
    IfSilent +2
      MessageBox MB_ICONSTOP|MB_OK "Stui could not record ownership of $INSTDIR. Installation has stopped."
    SetErrorLevel 1
    Abort
  ${EndIf}
  File "update-user-path.ps1"
  ClearErrors
  WriteRegStr HKCU "Software\${PRODUCT_NAME}" "NoticesDir" "$INSTDIR\stui-notices"
  ${If} ${Errors}
    SetErrorLevel 1
    Abort
  ${EndIf}
  SetOutPath "$INSTDIR\stui-notices"
  File "..\..\LICENSE"
  File "..\..\THIRD_PARTY_NOTICES.md"
  SetOutPath "$INSTDIR\stui-notices\docs"
  File "..\..\docs\THIRD_PARTY_NOTICES.md"

  SetOutPath "$INSTDIR\bin"

  ; Copy binaries (single binary) and the Windows Terminal launcher (#1854)
  File "stui.exe"
  File "codew.exe"
  File "stui.bat"

  ; Write uninstaller
  WriteUninstaller "$INSTDIR\Uninstall.exe"

  CreateDirectory "$SMPROGRAMS\${PRODUCT_NAME}"
  CreateShortCut "$SMPROGRAMS\${PRODUCT_NAME}\${PRODUCT_NAME}.lnk" "$INSTDIR\bin\stui.bat" "" "$INSTDIR\bin\stui.exe" 0

  ; NSIS strings default to 1024 characters. ReadRegStr returns an empty string
  ; when a registry value exceeds that limit, which used to make a long user
  ; PATH look absent and overwrite it. Use PowerShell/.NET registry APIs so the
  ; complete raw value and its REG_SZ/REG_EXPAND_SZ kind are preserved.
  Call AddToUserPath

  ; Store install directory for uninstaller
  WriteRegStr HKCU "Software\${PRODUCT_NAME}" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_NAME}" "DisplayName" "${PRODUCT_NAME}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_NAME}" "UninstallString" "$\"$INSTDIR\Uninstall.exe$\""
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_NAME}" "QuietUninstallString" "$\"$INSTDIR\Uninstall.exe$\" /S"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_NAME}" "Publisher" "${PRODUCT_PUBLISHER}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_NAME}" "URLInfoAbout" "${PRODUCT_WEB_SITE}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_NAME}" "DisplayVersion" "${VERSION}"
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_NAME}" "NoModify" 1
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_NAME}" "NoRepair" 1

  ; Calculate and store installed size
  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  IntFmt $0 "0x%08X" $0
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_NAME}" "EstimatedSize" "$0"
SectionEnd

Function AddToUserPath
  ExecWait '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$INSTDIR\update-user-path.ps1" -Operation Add -Entry "$INSTDIR\bin"' $0
  IntCmp $0 0 add_path_done
    DetailPrint "Failed to add Stui to the current-user PATH (exit code $0)."
    IfSilent +2
      MessageBox MB_ICONSTOP|MB_OK "Stui could not safely update your user PATH. Installation has stopped without replacing the existing PATH."
    SetErrorLevel 1
    Abort

  add_path_done:
    SendMessage ${HWND_BROADCAST} ${WM_WININICHANGE} 0 "STR:Environment" /TIMEOUT=5000
FunctionEnd

;--------------------------------
; Uninstaller Section
;--------------------------------
; Only a reviewed release build defines COMPILED_HOST. The component is
; explicitly opt-in and never changes [extension_host] runtime = "node".
!ifdef COMPILED_HOST
Section /o "Compiled plugin host (Bun, opt-in)" SecCompiledHost
  SetOutPath "$INSTDIR\bin"
  File "stui-extension-host.exe"
  File "stui-extension-host.LICENSES.txt"
  File "stui-extension-host.relink-source.tar.gz"
  File "stui-extension-host.release.json"
  WriteRegDWORD HKCU "Software\${PRODUCT_NAME}" "CompiledHostInstalled" 1
SectionEnd
!endif

!macro RemoveOwnedFile FILE
  ClearErrors
  Delete "${FILE}"
  ${If} ${Errors}
    DetailPrint "Could not remove ${FILE}."
    IntOp $R9 $R9 + 1
  ${EndIf}
!macroend

!macro RemoveOwnedDir DIR
  ClearErrors
  RMDir "${DIR}"
  ${If} ${Errors}
    ${IfNot} ${FileExists} "${DIR}\*.*"
      ${If} ${FileExists} "${DIR}"
        DetailPrint "Could not remove empty directory ${DIR}."
        IntOp $R9 $R9 + 1
      ${EndIf}
    ${EndIf}
  ${EndIf}
!macroend

Section "Uninstall"
  StrCpy $R9 0
  Call un.RequireOwnership

  ; Remove only Stui's exact entry before deleting the helper. The helper
  ; handles PATH values longer than NSIS_MAX_STRLEN without truncation.
  Call un.RemoveFromUserPath

  ; Remove binaries, launcher, and Start Menu shortcut (single binary)
  !insertmacro RemoveOwnedFile "$INSTDIR\bin\stui.exe"
  !insertmacro RemoveOwnedFile "$INSTDIR\bin\codew.exe"
  !insertmacro RemoveOwnedFile "$INSTDIR\bin\stui.bat"
  ReadRegStr $0 HKCU "Software\${PRODUCT_NAME}" "NoticesDir"
  ${If} $0 == "$INSTDIR\stui-notices"
    ${If} ${FileExists} "$INSTDIR\stui-notices\LICENSE"
      !insertmacro RemoveOwnedFile "$INSTDIR\stui-notices\LICENSE"
    ${EndIf}
    ${If} ${FileExists} "$INSTDIR\stui-notices\THIRD_PARTY_NOTICES.md"
      !insertmacro RemoveOwnedFile "$INSTDIR\stui-notices\THIRD_PARTY_NOTICES.md"
    ${EndIf}
    ${If} ${FileExists} "$INSTDIR\stui-notices\docs\THIRD_PARTY_NOTICES.md"
      !insertmacro RemoveOwnedFile "$INSTDIR\stui-notices\docs\THIRD_PARTY_NOTICES.md"
    ${EndIf}
    !insertmacro RemoveOwnedDir "$INSTDIR\stui-notices\docs"
    !insertmacro RemoveOwnedDir "$INSTDIR\stui-notices"
    ${If} $R9 == 0
      ClearErrors
      DeleteRegValue HKCU "Software\${PRODUCT_NAME}" "NoticesDir"
      ${If} ${Errors}
        IntOp $R9 $R9 + 1
      ${EndIf}
    ${EndIf}
  ${EndIf}
  Delete "$INSTDIR\bin\.stui-install.sha256"
  Delete "$INSTDIR\bin\stui.old-*"
  Delete "$INSTDIR\bin\codew.old-*"
  ReadRegDWORD $R0 HKCU "Software\${PRODUCT_NAME}" "CompiledHostInstalled"
  ${If} $R0 == 1
    !insertmacro RemoveOwnedFile "$INSTDIR\bin\stui-extension-host.exe"
    !insertmacro RemoveOwnedFile "$INSTDIR\bin\stui-extension-host.LICENSES.txt"
    !insertmacro RemoveOwnedFile "$INSTDIR\bin\stui-extension-host.relink-source.tar.gz"
    !insertmacro RemoveOwnedFile "$INSTDIR\bin\stui-extension-host.release.json"
  ${EndIf}
  !insertmacro RemoveOwnedFile "$SMPROGRAMS\${PRODUCT_NAME}\${PRODUCT_NAME}.lnk"
  !insertmacro RemoveOwnedDir "$SMPROGRAMS\${PRODUCT_NAME}"

  ${If} $R9 == 0
    ClearErrors
    ReadRegStr $0 HKCU "Software\${PRODUCT_NAME}" "InstallDir"
    ${IfNot} ${Errors}
      ClearErrors
      DeleteRegValue HKCU "Software\${PRODUCT_NAME}" "InstallDir"
      ${If} ${Errors}
        DetailPrint "Could not remove the Stui InstallDir registry value."
        IntOp $R9 $R9 + 1
      ${EndIf}
    ${EndIf}
    ClearErrors
    ReadRegDWORD $0 HKCU "Software\${PRODUCT_NAME}" "CompiledHostInstalled"
    ${IfNot} ${Errors}
      ClearErrors
      DeleteRegValue HKCU "Software\${PRODUCT_NAME}" "CompiledHostInstalled"
      ${If} ${Errors}
        DetailPrint "Could not remove the Stui CompiledHostInstalled registry value."
        IntOp $R9 $R9 + 1
      ${EndIf}
    ${EndIf}
    ClearErrors
    DeleteRegKey /ifempty HKCU "Software\${PRODUCT_NAME}"
    ClearErrors
    ReadRegStr $0 HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_NAME}" "DisplayName"
    ${IfNot} ${Errors}
      ClearErrors
      DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PRODUCT_NAME}"
      ${If} ${Errors}
        DetailPrint "Could not remove the Stui uninstall registration."
        IntOp $R9 $R9 + 1
      ${EndIf}
    ${EndIf}
  ${EndIf}

  ${If} $R9 == 0
    !insertmacro RemoveOwnedFile "$INSTDIR\Uninstall.exe"
    ${If} $R9 == 0
      !insertmacro RemoveOwnedFile "$INSTDIR\.stui-install"
    ${EndIf}
    ${If} $R9 == 0
      !insertmacro RemoveOwnedFile "$INSTDIR\update-user-path.ps1"
    ${EndIf}
  ${EndIf}

  !insertmacro RemoveOwnedDir "$INSTDIR\bin"
  !insertmacro RemoveOwnedDir "$INSTDIR"

  ${If} $R9 > 0
    DetailPrint "Stui uninstall did not remove $R9 item(s)."
    IfSilent +2
      MessageBox MB_ICONEXCLAMATION|MB_OK "Stui uninstall did not remove $R9 item(s). Check the uninstall details; if Uninstall.exe is still present, run it again, otherwise remove the remaining Stui files manually."
    SetErrorLevel 1
  ${EndIf}
SectionEnd

Function un.RequireOwnership
  !insertmacro ReadInstallOwner
  StrCmp $1 "Stui" un_ownership_ok

    DetailPrint "Refusing to uninstall: $INSTDIR is not a Stui-owned install root."
    IfSilent +2
      MessageBox MB_ICONSTOP|MB_OK "Stui could not verify that $INSTDIR is its installation. No files were removed."
    SetErrorLevel 1
    Abort

  un_ownership_ok:
FunctionEnd

Function un.RemoveFromUserPath
  ExecWait '"$SYSDIR\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$INSTDIR\update-user-path.ps1" -Operation Remove -Entry "$INSTDIR\bin"' $0
  IntCmp $0 0 remove_path_done
    DetailPrint "Failed to remove Stui from the current-user PATH (exit code $0)."
    IfSilent +2
      MessageBox MB_ICONSTOP|MB_OK "Stui could not safely update your user PATH. Uninstallation has stopped without removing Stui files or replacing the existing PATH."
    SetErrorLevel 1
    Abort

  remove_path_done:
    SendMessage ${HWND_BROADCAST} ${WM_WININICHANGE} 0 "STR:Environment" /TIMEOUT=5000
FunctionEnd
