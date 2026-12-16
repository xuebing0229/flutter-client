import 'package:flutter/material.dart';
import '../../../core/theme/guild_layered_material.dart';
import '../../../core/user_error_message.dart';

import '../../../core/portability/app_backup_data.dart';
import '../../../core/portability/full_backup_logic.dart';
import '../../../core/sync/portable_sync_workspace_validator.dart';

/// Validate the same complete backup before showing confirmation on either host.
Future<bool> confirmValidatedFullBackupRestore(BuildContext context, {
  required AppBackupData backup,
  required String? currentAccountId,
  required bool includesAssets,
}) async {
  validateBackupForCurrentAccount(
    backup: backup, currentAccountId: currentAccountId,
  );
  final accountId = currentAccountId ?? backup.accountSyncState?.accountId;
  if (accountId == null) {
    throw const FormatException('这份备份没有账号归属信息，不能恢复。');
  }
  PortableSyncWorkspaceValidator.validateBackup(
    backup: backup, accountId: accountId,
  );
  // Reject malformed auxiliary metadata before any workspace data is replaced.
  parseScreenshotImportHistory(backup);
  if (!includesAssets && backup.settings['desktopPetBackup'] != null) {
    throw const FormatException('桌宠备份缺少随包美术文件。');
  }
  if (!context.mounted) return false;
  return confirmFullBackupRestore(
    context, backup: backup, includesAssets: includesAssets,
  );
}

String fullBackupRestoreErrorMessage(Object error) => userErrorMessage(
  error, action: error is FormatException ? '备份文件无效' : '导入失败',
);

Future<bool> confirmFullBackupRestore(BuildContext context, {
  required AppBackupData backup,
  required bool includesAssets,
}) async {
  final referenceImageCount = backupReferenceImageCount(backup);
  final legacyAssetWarning =
      !includesAssets && referenceImageCount > 0
      ? '\n\n注意：这是旧版 JSON 备份，里面只有参考图记录，没有图片原文件。'
            '如果本机和已配对设备也没有这些图片，图片将无法恢复。'
      : '';

  return await showDialog<bool>(
    context: context,
    builder: (context) {
      final exported = backup.exportedAt.toLocal();
      return GuildAlertDialog(
        title: const Text('导入完整备份？'),
        content: Text(
          '备份时间：${formatBackupDateTime(exported)}\n'
          '排单：${backup.orders.length} 条\n'
          '成品：${backup.products.length} 条\n'
          '节点预设：${backup.nodePresets.length} 套\n'
          '专注记录：${backup.focusSessions.length} 条\n'
          '参考图：$referenceImageCount 张\n\n'
          '导入会用备份内容覆盖当前本地数据。'
          '$legacyAssetWarning',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('确认导入'),
          ),
        ],
      );
    },
  ) ?? false;
}

String formatBackupDateTime(DateTime value) {
  String two(int number) => number.toString().padLeft(2, '0');
  return '${value.year}-${two(value.month)}-${two(value.day)} '
      '${two(value.hour)}:${two(value.minute)}';
}
