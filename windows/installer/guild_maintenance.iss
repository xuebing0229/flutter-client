var
  RemoveUserDataOnUninstall: Boolean;

function StopInstalledProcesses(var ResultCode: Integer): Boolean;
var
  PowerShellPath, InstallDir, Command, Parameters: String;
begin
  Result := False;
  ResultCode := -1;
  PowerShellPath := ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe');
  if not FileExists(PowerShellPath) then
    Exit;

  InstallDir := ExpandConstant('{app}');
  StringChangeEx(InstallDir, '''', '''''', True);
  Command :=
    '$targets = @([IO.Path]::GetFullPath(''' + InstallDir +
    '\{#MyAppExeName}''), [IO.Path]::GetFullPath(''' + InstallDir +
    '\syncthing\syncthing.exe''), [IO.Path]::GetFullPath(''' + InstallDir +
    '\desktop_pet\AdventurersGuild.DesktopPet.exe'')); ' +
    '$deadline = (Get-Date).AddSeconds(15); ' +
    'do { ' +
    '$running = @(Get-Process -Name ''adventurers_guild'',''syncthing'',''AdventurersGuild.DesktopPet'' -ErrorAction SilentlyContinue | ' +
    'Where-Object { $_.Path -and $targets -contains [IO.Path]::GetFullPath($_.Path) }); ' +
    'if ($running.Count -eq 0) { exit 0 }; ' +
    '$running | Stop-Process -Force -ErrorAction SilentlyContinue; ' +
    'Start-Sleep -Milliseconds 250 ' +
    '} while ((Get-Date) -lt $deadline); exit 1';
  Parameters :=
    '-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "' +
    Command + '"';
  if not Exec(
    PowerShellPath, Parameters, '', SW_HIDE, ewWaitUntilTerminated, ResultCode
  ) then
    Exit;
  Result := ResultCode = 0;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
begin
  Result := '';
  if not StopInstalledProcesses(ResultCode) then
    Result := '无法在安装前关闭旧版冒险者公会、桌宠或内置同步核心。请关闭后重试。';
end;

function InitializeUninstall(): Boolean;
var
  Choice, I: Integer;
begin
  if UninstallSilent then
  begin
    { Unattended uninstall retains personal data unless explicitly requested. }
    RemoveUserDataOnUninstall := False;
    for I := 1 to ParamCount do
      if CompareText(ParamStr(I), '/PURGEDATA') = 0 then
        RemoveUserDataOnUninstall := True;
    Result := True;
    Exit;
  end;

  Choice := MsgBox(
    '是否同时删除这台电脑上的冒险者公会个人数据？' + #13#10 + #13#10 +
    '选择“是”：删除本版本的本机账号、排单、成品、同步记录、桌宠素材、截图导入记录和设置。' + #13#10 +
    '选择“否”：只删除程序，个人数据会保留，之后重新安装仍可继续使用。' + #13#10 + #13#10 +
    '你自己导出的备份文件和保存到其他位置的图片不会被删除。' + #13#10 + #13#10 +
    '旧版曾共用的、归属尚未确认的数据会单独保留。',
    mbConfirmation,
    MB_YESNOCANCEL
  );

  if Choice = IDCANCEL then
  begin
    Result := False;
    Exit;
  end;

  RemoveUserDataOnUninstall := Choice = IDYES;
  Result := True;
end;

procedure DeleteOwnedDirectory(const Path: String);
begin
  if DirExists(Path) and not DelTree(Path, True, True, True) then
    SuppressibleMsgBox('部分文件未能删除：' + Path, mbInformation, MB_OK, IDOK);
end;

procedure CleanupManagedUpdateCache();
var
  DownloadDir, UpdateRoot: String;
begin
  { Read the resolved known folder, including relocated Downloads folders. }
  if not RegQueryStringValue(HKCU,
    'Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders',
    '{374DE290-123F-4565-9164-39C4925E467B}', DownloadDir) then
  begin
    DownloadDir := GetEnv('USERPROFILE');
    if DownloadDir = '' then
      Exit;
    DownloadDir := DownloadDir + '\Downloads';
  end;
  if DownloadDir = '' then
    Exit;

  UpdateRoot := AddBackslash(DownloadDir) + 'AdventurersGuild\updates';
  DeleteOwnedDirectory(UpdateRoot + '\{#GuildChannel}');
#ifdef GuildBeta
  { Previous Beta caches were stored directly in updates. Do not remove
    the Internal subdirectory or anything in the parent downloads folder. }
  DelTree(UpdateRoot + '\app-beta-*.zip', False, True, False);
  DelTree(UpdateRoot + '\app-beta-*.zip.part', False, True, False);
  DeleteFile(UpdateRoot + '\windows-update.log');
  DeleteFile(UpdateRoot + '\apply-windows-update.ps1');
  DelTree(UpdateRoot + '\stage-*', False, True, True);
  DelTree(UpdateRoot + '\backup-*', False, True, True);
#endif
  RemoveDir(UpdateRoot);
  RemoveDir(ExtractFileDir(UpdateRoot));
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  ResultCode: Integer;
  SupportDir: String;
begin
  if CurUninstallStep = usUninstall then
  begin
    if not StopInstalledProcesses(ResultCode) then
    begin
      MsgBox(
        '无法关闭正在运行的冒险者公会、桌宠或内置同步核心。请先关闭后再卸载。',
        mbError,
        MB_OK
      );
      Abort;
    end;
  end;

  if CurUninstallStep = usPostUninstall then
  begin
    CleanupManagedUpdateCache();

    if RemoveUserDataOnUninstall then
    begin
      SupportDir := ExpandConstant('{userappdata}\{#GuildCompany}\{#GuildProduct}');
      DeleteOwnedDirectory(SupportDir);
      DeleteOwnedDirectory(SupportDir + '.legacy-backup');
      DeleteOwnedDirectory(SupportDir + '.migrating');
      RemoveDir(ExtractFileDir(SupportDir));
      { The pre-isolation data directory cannot be attributed to one edition. }
      if DirExists(ExpandConstant('{userappdata}\com.workspace.client\Adventurers Guild')) then
        SuppressibleMsgBox('已保留旧版共用数据，避免误删其他版本的数据。', mbInformation, MB_OK, IDOK);
    end;
  end;
end;
