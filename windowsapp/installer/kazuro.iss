; Builds the one-file Windows installer: kazuro-setup.exe.
; Installs for the current user only (no admin prompt) into
; %LOCALAPPDATA%\Programs\Kazuro, where yt-dlp can update itself.
; Installing a newer version over an older one upgrades it.
;
; Build (after packaging the app into dist\kazuro, see AGENTS.md):
;   ISCC.exe /DAppVersion=2026.10.23 installer\kazuro.iss

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#define AppName "Kazuro"
#define AppExe "kazuro.exe"
; What the app was called before the rename, to clean up after it
#define OldExe "ascent.music.exe"
#define OldDir "{localappdata}\Programs\ascent.music"

[Setup]
; Keep this id forever: it's how upgrades find the installed app
AppId={{6E2B5D1C-9A4F-4C8E-B7D2-3F1A0C9E5B47}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppName}
DefaultDirName={localappdata}\Programs\Kazuro
; Older versions lived in Programs\ascent.music: move them here
UsePreviousAppDir=no
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
DisableDirPage=yes
DisableReadyPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\dist
OutputBaseFilename=kazuro-setup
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
Source: "..\dist\kazuro\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[InstallDelete]
; Files from older versions that the app no longer uses
Type: files; Name: "{app}\flutter_acrylic_plugin.dll"
; Shortcuts from before the app was renamed to Kazuro
Type: files; Name: "{userprograms}\ascent.music.lnk"
Type: files; Name: "{userdesktop}\ascent.music.lnk"
; The old install folder (ascent.music.exe), now that the app lives in Kazuro
Type: filesandordirs; Name: "{#OldDir}"

[Icons]
Name: "{userprograms}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{userdesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "Open {#AppName}"; Flags: nowait postinstall skipifsilent
; In-app updates install silently, then start the new version
Filename: "{app}\{#AppExe}"; Flags: nowait skipifnotsilent

[Code]
// An older version runs from the old folder, which the installer removes:
// close it first (the installer only closes apps in the new folder itself)
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Code: Integer;
begin
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM {#OldExe}', '',
    SW_HIDE, ewWaitUntilTerminated, Code);
  Result := '';
end;
