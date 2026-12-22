Unicode true
!include "MUI2.nsh"
!include "x64.nsh"
!include "LogicLib.nsh"
!ifndef VERSION
!error "Version required"
!endif
Name "听题剪贴板 ${VERSION}"
OutFile "..\dist\HearClip-Windows-x64-${VERSION}-preview.2-Setup.exe"
RequestExecutionLevel user
InstallDir "$LOCALAPPDATA\Programs\HearClip"
SetCompressor /SOLID lzma
SetCompressorDictSize 32
ShowInstDetails show
ShowUninstDetails show
VIProductVersion "${VERSION}.2"
VIAddVersionKey /LANG=2052 "ProductName" "听题剪贴板"
VIAddVersionKey /LANG=2052 "FileDescription" "听题剪贴板 x64 离线安装程序"
VIAddVersionKey /LANG=2052 "FileVersion" "${VERSION}.2"
VIAddVersionKey /LANG=2052 "LegalCopyright" "HearClip"
!define MUI_ICON "..\src\Desktop\HearClip.ico"
!define MUI_UNICON "..\src\Desktop\HearClip.ico"
!define MUI_WELCOMEPAGE_TEXT "安装到当前用户目录，包含本机中英文语音模型和 .NET 运行库。$\r$\n$\r$\n首次运行会尝试注册数字键 1 / 2。启用期间会占用数字输入，可关闭或改键。$\r$\n$\r$\n安装前请从系统托盘退出正在运行的听题剪贴板。"
!define MUI_FINISHPAGE_RUN "$INSTDIR\HearClip.exe"
!define MUI_FINISHPAGE_RUN_TEXT "打开听题剪贴板"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "SimpChinese"
!define UNINSTALL "Software\Microsoft\Windows\CurrentVersion\Uninstall\HearClip"

!macro CheckClosed
  System::Call 'kernel32::OpenMutexW(i 0x00100000, i 0, w "Local\HearClip.Desktop.Single") p.r0'
  ${If} $0 != 0
    System::Call 'kernel32::CloseHandle(p r0)'
    MessageBox MB_OK|MB_ICONEXCLAMATION "请先在系统托盘中退出听题剪贴板。" /SD IDOK
    Abort
  ${EndIf}
!macroend

Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_OK|MB_ICONSTOP "本安装包需要 x64 Windows 系统。" /SD IDOK
    Abort
  ${EndIf}
  !insertmacro CheckClosed
  SetShellVarContext current
FunctionEnd
Function un.onInit
  !insertmacro CheckClosed
  SetShellVarContext current
FunctionEnd
Section "听题剪贴板" SEC_APP
  !insertmacro CheckClosed
  SetOutPath "$INSTDIR"
  File /r "..\artifacts\publish\*"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateShortcut "$SMPROGRAMS\听题剪贴板.lnk" "$INSTDIR\HearClip.exe"
  CreateShortcut "$DESKTOP\听题剪贴板.lnk" "$INSTDIR\HearClip.exe"
  WriteRegStr HKCU "${UNINSTALL}" "DisplayName" "听题剪贴板"
  WriteRegStr HKCU "${UNINSTALL}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${UNINSTALL}" "DisplayIcon" "$INSTDIR\HearClip.exe"
  WriteRegStr HKCU "${UNINSTALL}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegDWORD HKCU "${UNINSTALL}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTALL}" "NoRepair" 1
SectionEnd
Section "Uninstall"
  !insertmacro CheckClosed
  Delete "$SMPROGRAMS\听题剪贴板.lnk"
  Delete "$DESKTOP\听题剪贴板.lnk"
  !include "..\artifacts\delete-files.nsh"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  DeleteRegKey HKCU "${UNINSTALL}"
SectionEnd
