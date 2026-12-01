import 'dart:typed_data';

import 'app_backup_data.dart';
import 'backup_asset_rules.dart';
import 'full_backup_logic.dart';

/// Asset references use the same paths as the native complete ZIP.
Set<String> backupAssetPaths(AppBackupData? backup) => {
  if (backup != null) ...[
    for (final order in backup.orders)
      for (final image in order.referenceImages) image.relativePath,
    for (final product in backup.products)
      for (final image in product.referenceImages) image.relativePath,
    ...BackupAssetRules.desktopPetAssetPaths(backup.settings['desktopPetBackup']),
  ],
};

/// Browser storage has no native atomic directory swap. Preserve the original
/// assets and screenshot markers until the workspace transaction commits.
class BackupRestoreAssets {
  BackupRestoreAssets._({
    required this.incoming,
    required this.previous,
    required this.stalePaths,
    required this.history,
    required this.previousHistory,
    required this.writeAsset,
    required this.deleteAssets,
    required this.replaceHistory,
  });

  final Map<String, Uint8List> incoming;
  final Map<String, Uint8List?> previous;
  final Set<String> stalePaths;
  final Set<String>? history;
  final Set<String>? previousHistory;
  final Future<void> Function(String, Uint8List) writeAsset;
  final Future<void> Function(Iterable<String>) deleteAssets;
  final Future<void> Function(Iterable<String>) replaceHistory;

  static Future<BackupRestoreAssets> prepare({
    required AppBackupData backup,
    required AppBackupData? previousBackup,
    required bool includesAssets,
    required Map<String, Uint8List> assets,
    required Future<Uint8List?> Function(String) readAsset,
    required Future<void> Function(String, Uint8List) writeAsset,
    required Future<void> Function(Iterable<String>) deleteAssets,
    required Future<Set<String>> Function() readHistory,
    required Future<void> Function(Iterable<String>) replaceHistory,
  }) async {
    final incoming = <String, Uint8List>{};
    final previous = <String, Uint8List?>{};
    final paths = backupAssetPaths(backup);
    if (includesAssets) {
      for (final path in paths) {
        final bytes = assets[path];
        if (bytes == null) {
          throw FormatException('完整备份缺少素材：$path');
        }
        incoming[path] = bytes;
      }
      for (final path in incoming.keys) {
        previous[path] = await readAsset(path);
      }
    } else if (backup.settings['desktopPetBackup'] != null) {
      throw const FormatException('桌宠备份缺少随包美术文件。');
    }

    final history = parseScreenshotImportHistory(backup);
    return BackupRestoreAssets._(
      incoming: incoming,
      previous: previous,
      stalePaths: includesAssets
          ? backupAssetPaths(previousBackup).difference(paths)
          : <String>{},
      history: history,
      previousHistory: history == null ? null : await readHistory(),
      writeAsset: writeAsset,
      deleteAssets: deleteAssets,
      replaceHistory: replaceHistory,
    );
  }

  Future<void> apply() async {
    for (final entry in incoming.entries) {
      await writeAsset(entry.key, entry.value);
    }
    if (history != null) await replaceHistory(history!);
  }

  Future<void> rollback() async {
    for (final entry in previous.entries) {
      final bytes = entry.value;
      if (bytes == null) {
        await deleteAssets([entry.key]);
      } else {
        await writeAsset(entry.key, bytes);
      }
    }
    if (previousHistory != null) await replaceHistory(previousHistory!);
  }

  Future<void> cleanup() => deleteAssets(stalePaths);
}
