param(
  [Parameter(Mandatory=$true)][ValidateSet('beta','internal')][string]$Channel,
  [Parameter(Mandatory=$true)][string]$Setup
)
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_OS -ne 'Windows') {
  throw 'This destructive fixture test is restricted to disposable Windows CI runners.'
}
$Setup = (Resolve-Path $Setup).Path
$label = if ($Channel -eq 'internal') { 'Internal' } else { 'Beta' }
$other = if ($Channel -eq 'internal') { 'beta' } else { 'internal' }
$otherLabel = if ($other -eq 'internal') { 'Internal' } else { 'Beta' }
$roaming = [Environment]::GetFolderPath('ApplicationData')
$ownData = Join-Path $roaming "com.workspace.client.$Channel\Adventurers Guild $label"
$otherData = Join-Path $roaming "com.workspace.client.$other\Adventurers Guild $otherLabel"
$legacyData = Join-Path $roaming 'com.workspace.client\Adventurers Guild'
$shellFolders = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders'
$downloads = $shellFolders.'{374DE290-123F-4565-9164-39C4925E467B}'
if (-not $downloads) { $downloads = Join-Path $env:USERPROFILE 'Downloads' }
$downloadRoot = Join-Path $downloads 'AdventurersGuild'
$updates = Join-Path $downloadRoot 'updates'
$ownCache = Join-Path $updates $Channel
$otherCache = Join-Path $updates $other
$installDir = Join-Path $env:RUNNER_TEMP "guild-uninstall-$Channel"
foreach ($dir in @($ownData,$otherData,$legacyData,$downloadRoot,$installDir)) {
  if (Test-Path -LiteralPath $dir) { throw "Fixture must start clean: $dir" }
}
function Put([string]$Path) {
  New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path) | Out-Null
  Set-Content -LiteralPath $Path -Value 'fixture sentinel'
}
function Require-Exists([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { throw "Unexpected removal: $Path" }
}
function Require-Removed([string]$Path) {
  if (Test-Path -LiteralPath $Path) { throw "Unexpected residue: $Path" }
}
function Install-Guild {
  $p = Start-Process -FilePath $Setup -ArgumentList @(
    '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/SP-',('/DIR="' + $installDir + '"')
  ) -Wait -PassThru
  if ($p.ExitCode -ne 0) { throw "Installer exit $($p.ExitCode)" }
  Require-Exists (Join-Path $installDir 'adventurers_guild.exe')
}
function Uninstall-Guild([bool]$Purge) {
  $uninstaller = Get-ChildItem -LiteralPath $installDir -Filter 'unins*.exe' |
    Select-Object -First 1
  if (-not $uninstaller) { throw 'Uninstall program not generated.' }
  $args = @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART')
  if ($Purge) { $args += '/PURGEDATA' }
  $p = Start-Process -FilePath $uninstaller.FullName -ArgumentList $args -Wait -PassThru
  if ($p.ExitCode -ne 0) { throw "Uninstaller exit $($p.ExitCode)" }
  Require-Removed (Join-Path $installDir 'adventurers_guild.exe')
}
$otherId = if ($other -eq 'internal') {
  '{4B17F5BD-B2B4-4FB2-9E60-14D5A5E2B491}_is1'
} else { '{8E886A0E-6E19-4E6F-9A26-0F39E7E7A2C4}_is1' }
$otherKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$otherId"
if (Test-Path -LiteralPath $otherKey) { throw 'Unexpected existing other edition registry entry.' }
Install-Guild
# A single-edition upgrade must launch normally with its existing data.
Put (Join-Path $legacyData 'automatic-migration.txt')
$app = Start-Process -FilePath (Join-Path $installDir 'adventurers_guild.exe') -WorkingDirectory $installDir -PassThru
try {
  $marker = Join-Path $ownData 'windows-storage-choice-v1.txt'
  $deadline = (Get-Date).AddSeconds(45)
  while (-not (Test-Path -LiteralPath $marker) -and (Get-Date) -lt $deadline) {
    if ($app.HasExited) { throw "App exited before creating its isolated profile: $($app.ExitCode)" }
    Start-Sleep -Milliseconds 500
  }
  Require-Exists $marker
  if ((Get-Content -LiteralPath $marker -Raw).Trim() -ne 'transferred') {
    throw 'Single edition did not silently transfer old data.'
  }
  Require-Exists (Join-Path $ownData 'automatic-migration.txt')
  Require-Exists (Join-Path "$ownData.legacy-backup" 'automatic-migration.txt')
  Require-Removed $legacyData
} finally {
  if (-not $app.HasExited) { Stop-Process -Id $app.Id -Force; $app.WaitForExit() }
}
# A second registered edition must prevent an automatic transfer.
Remove-Item -LiteralPath $ownData -Recurse -Force
Remove-Item -LiteralPath "$ownData.legacy-backup" -Recurse -Force
New-Item -Path $otherKey -Force | Out-Null
Set-ItemProperty -LiteralPath $otherKey -Name 'DisplayVersion' -Value 'other-edition-sentinel'
Put (Join-Path $legacyData 'dual-edition-data.txt')
Install-Guild
if ((Get-ItemProperty -LiteralPath $otherKey).DisplayVersion -ne 'other-edition-sentinel') {
  throw 'Installer modified the other edition registry entry.'
}
$app = Start-Process -FilePath (Join-Path $installDir 'adventurers_guild.exe') -WorkingDirectory $installDir -PassThru
try {
  # Wait for the real Flutter window, then give the startup gate time to render.
  $deadline = (Get-Date).AddSeconds(45)
  do {
    $app.Refresh()
    if ($app.HasExited) { throw 'Dual-edition app exited before prompting.' }
    if ($app.MainWindowHandle -ne 0) { break }
    Start-Sleep -Milliseconds 500
  } while ((Get-Date) -lt $deadline)
  if ($app.MainWindowHandle -eq 0) { throw 'Dual-edition window not created.' }
  Start-Sleep -Seconds 3
  Require-Removed (Join-Path $ownData 'windows-storage-choice-v1.txt')
  Require-Exists (Join-Path $legacyData 'dual-edition-data.txt')
} finally {
  if (-not $app.HasExited) { Stop-Process -Id $app.Id -Force; $app.WaitForExit() }
}
$ownFile = Join-Path $ownData 'fixture-account.txt'
$otherFile = Join-Path $otherData 'fixture-account.txt'
$legacyFile = Join-Path $legacyData 'legacy-shared.txt'
$otherCacheFile = Join-Path $otherCache 'other-package.zip'
$export = Join-Path $downloadRoot 'user-export.txt'
$unrelated = Join-Path $installDir 'user-file.txt'
foreach ($file in @($ownFile,$otherFile,$legacyFile,$otherCacheFile,$export,$unrelated,(Join-Path $ownCache 'own-package.zip'))) { Put $file }

Uninstall-Guild $false
Require-Exists $ownFile
Require-Removed $ownCache
foreach ($file in @($otherFile,$legacyFile,$otherCacheFile,$export,$unrelated)) { Require-Exists $file }

Install-Guild
Put (Join-Path $ownCache 'own-package.zip')
Put (Join-Path "$ownData.legacy-backup" 'legacy-original.txt')
Put (Join-Path "$ownData.migrating" 'staged.txt')
Uninstall-Guild $true
foreach ($dir in @($ownData,"$ownData.legacy-backup","$ownData.migrating",$ownCache)) { Require-Removed $dir }
foreach ($file in @($otherFile,$legacyFile,$otherCacheFile,$export,$unrelated)) { Require-Exists $file }
if ((Get-ItemProperty -LiteralPath $otherKey).DisplayVersion -ne 'other-edition-sentinel') {
  throw 'Uninstaller modified the other edition registry entry.'
}
Write-Output "Windows $Channel install, profile identity, retain and purge checks passed."
