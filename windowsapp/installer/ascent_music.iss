; Builds the one-file Windows installer: ascent.music-setup.exe.
; Installs for the current user only (no admin prompt) into
; %LOCALAPPDATA%\Programs\ascent.music, where yt-dlp can update itself.
; Installing a newer version over an older one upgrades it in place.
;
; Build (after packaging the app into dist\ascent.music, see AGENTS.md):
;   ISCC.exe /DAppVersion=2026.10.23 installer\ascent_music.iss

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#define AppName "Kazuro"
#define AppExe "ascent.music.exe"

[Setup]
; Keep this id forever: it's how upgrades find the installed app
AppId={{6E2B5D1C-9A4F-4C8E-B7D2-3F1A0C9E5B47}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppName}
; The folder keeps its old name so existing installs upgrade in place
DefaultDirName={localappdata}\Programs\ascent.music
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
DisableDirPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\dist
OutputBaseFilename=ascent.music-setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
; Close a running copy before replacing its files, start it again after
CloseApplications=yes
RestartApplications=no

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Shortcuts:"

[Files]
Source: "..\dist\ascent.music\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[InstallDelete]
; Files from older versions that the app no longer uses
Type: files; Name: "{app}\flutter_acrylic_plugin.dll"
; Shortcuts from before the app was renamed to Kazuro
Type: files; Name: "{userprograms}\ascent.music.lnk"
Type: files; Name: "{userdesktop}\ascent.music.lnk"

[Icons]
Name: "{userprograms}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{userdesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "Open {#AppName}"; Flags: nowait postinstall skipifsilent
; In-app updates install silently, then start the new version
Filename: "{app}\{#AppExe}"; Flags: nowait skipifnotsilent
