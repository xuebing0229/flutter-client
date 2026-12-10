#ifndef MyAppVersion
  #define MyAppVersion "0.1.9"
#endif

#ifndef MyAppIconVersion
  #define MyAppIconVersion MyAppVersion
#endif
#define MyAppName "冒险者公会"
#define MyAppExeName "adventurers_guild.exe"

[Setup]
AppId={{4B17F5BD-B2B4-4FB2-9E60-14D5A5E2B491}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher=xuebing0229
DefaultDirName={localappdata}\Programs\AdventurersGuildInternal
DefaultGroupName=冒险者公会
DisableProgramGroupPage=yes
DisableDirPage=no
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputBaseFilename=app-windows-internal-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\app_icon_{#MyAppIconVersion}.ico
ChangesAssociations=yes
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
UsePreviousAppDir=yes
UsePreviousTasks=yes

[Tasks]
Name: "desktopicon"; Description: "创建桌面快捷方式"; GroupDescription: "快捷方式："; Flags: unchecked

[Files]
Source: "..\..\build\windows\x64\runner\Release\app_icon_{#MyAppIconVersion}.ico"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Excludes: "app_icon*.ico"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\冒险者公会"; Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"; IconFilename: "{app}\app_icon_{#MyAppIconVersion}.ico"
Name: "{autoprograms}\卸载冒险者公会"; Filename: "{uninstallexe}"
Name: "{autodesktop}\冒险者公会"; Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"; IconFilename: "{app}\app_icon_{#MyAppIconVersion}.ico"; Tasks: desktopicon

[InstallDelete]
Type: files; Name: "{autodesktop}\冒险者公会.lnk"; Tasks: desktopicon
Type: files; Name: "{autoprograms}\冒险者公会.lnk"
Type: files; Name: "{app}\app_icon_*.ico"

[Run]
Filename: "{sys}\WindowsPowerShell\v1.0\powershell.exe"; Parameters: "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File ""{app}\refresh_app_shortcuts.ps1"" -ExePath ""{app}\{#MyAppExeName}"""; Flags: runhidden; StatusMsg: "正在刷新应用快捷方式和图标…"
Filename: "{app}\{#MyAppExeName}"; Description: "启动冒险者公会"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
Type: filesandordirs; Name: "{app}\data"
Type: filesandordirs; Name: "{app}\desktop_pet"
Type: filesandordirs; Name: "{app}\syncthing"
Type: filesandordirs; Name: "{app}\paddleocr"
Type: files; Name: "{app}\app_icon_*.ico"
Type: files; Name: "{app}\app_icon.ico"
Type: dirifempty; Name: "{app}"


#define GuildChannel "internal"
#define GuildCompany "com.workspace.client.internal"
#define GuildProduct "Adventurers Guild Internal"

[Code]
#include "guild_maintenance.iss"
