import '../portability/app_backup_data.dart';
import '../portability/full_backup_logic.dart';
import '../sync/portable_sync_workspace_validator.dart';
import 'account_models.dart';

/// Native account package validation, shared by browser and native hosts.
AccountSyncState validateAccountPackage(AppBackupData backup) {
  final account = backup.accountSyncState;
  if (account == null || !account.hasCredentials) {
    throw const FormatException('这份数据包没有可用的账号登录信息。');
  }
  requireValidAccountId(account.accountId);
  if (backup.settings['bootstrapOnly'] == true) return account;
  if (backup.syncRecords == null) {
    throw const FormatException(
      '这份数据包不包含双端同步历史，不能用于设备加入。'
      '请从原设备重新生成添加设备二维码或完整备份。',
    );
  }
  PortableSyncWorkspaceValidator.validateBackup(
    backup: backup,
    accountId: account.accountId,
  );
  parseScreenshotImportHistory(backup);
  parseScreenshotPriceMemory(backup);
  return account;
}

/// Rejoining must never replace a readable workspace for an active account.
/// The host supplies only its storage adapter; corrupt data remains recoverable.
Future<void> ensureAccountPackageCanAdopt({
  required bool hasActiveLocalAccount,
  required Future<bool> Function() hasReadableWorkspace,
}) async {
  if (!hasActiveLocalAccount) return;
  var readable = false;
  try {
    readable = await hasReadableWorkspace();
  } catch (_) {
    // A damaged local workspace is exactly when re-import is needed.
  }
  if (readable) {
    throw const FormatException(
      '这个账号已经安全保存在本机，不需要再次加入。'
      '请返回账号选择直接登录；如果要恢复备份，请登录后从设置中导入。',
    );
  }
}
