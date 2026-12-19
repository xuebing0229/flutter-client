import 'dart:convert';

import 'app_backup_data.dart';
import '../sync/sync_models.dart';
import '../sync/sync_merge_engine.dart';
import '../sync/sync_reference_image_gc.dart';
import '../../features/imports/data/screenshot_import_history_common.dart';
import 'workspace_image_asset.dart';
import '../theme/app_theme_background.dart';
import '../../features/focus/state/focus_store.dart';
import '../../features/orders/data/node_presets.dart';
import '../../features/orders/domain/queue_order.dart';
import '../../features/orders/state/order_store.dart';
import '../../features/products/state/product_store.dart';

AppBackupData withFullBackupMetadata(
  AppBackupData source, {
  Iterable<String>? screenshotImportHistory,
  List<Map<String, dynamic>>? screenshotPriceMemory,
  Object? desktopPetBackup,
}) {
  final settings = <String, dynamic>{...source.settings};
  if (screenshotImportHistory != null) {
    settings['screenshotImportHistory'] =
        screenshotImportHistory.where((item) => item.isNotEmpty).toSet().toList()
          ..sort();
  }
  if (screenshotPriceMemory != null) {
    settings['screenshotPriceMemory'] = screenshotPriceMemory;
  }
  if (desktopPetBackup != null) {
    settings['desktopPetBackup'] = desktopPetBackup;
  }
  return AppBackupData(
    exportedAt: source.exportedAt,
    orders: source.orders,
    products: source.products,
    nodePresets: source.nodePresets,
    focusSessions: source.focusSessions,
    accountSyncState: source.accountSyncState,
    syncRecords: source.syncRecords,
    settings: settings,
  );
}

Set<String>? parseScreenshotImportHistory(AppBackupData backup) {
  final raw = backup.settings['screenshotImportHistory'];
  if (raw == null) return null;
  if (raw is! List || raw.any((item) => item is! String)) {
    throw const FormatException('截图导入历史格式无效。');
  }
  return raw.cast<String>().where((item) => item.isNotEmpty).toSet();
}

List<Map<String, dynamic>>? parseScreenshotPriceMemory(AppBackupData backup) {
  final raw = backup.settings['screenshotPriceMemory'];
  if (raw == null) return null;
  if (raw is! List) throw const FormatException('截图稿价记忆格式无效。');
  final memory = ScreenshotPriceMemory();
  for (final record in raw) {
    if (record is! Map || record['updatedAt'] is! int ||
        decodeScreenshotPrice(record['key'], record['price']) == null) {
      throw const FormatException('截图稿价记忆条目无效。');
    }
    memory.addRecord(record);
  }
  return memory.records;
}

/// One native reference traversal for export, import, rollback and summaries.
Iterable<({String owner, OrderReferenceImage image})> backupReferenceImages(
  AppBackupData backup,
) sync* {
  for (final order in backup.orders) {
    for (final image in order.referenceImages) {
      yield (owner: '排单', image: image);
    }
  }
  for (final product in backup.products) {
    for (final image in product.referenceImages) {
      yield (owner: '成品', image: image);
    }
  }
}

/// Account images share the same archive and restore transaction. The
/// reference-image count still counts only actual order/product references.
typedef WorkspaceImageReference =
    ({String owner, String fileName, String relativePath, int sizeBytes});

Iterable<WorkspaceImageReference> backupWorkspaceImages(AppBackupData backup) sync* {
  for (final reference in backupReferenceImages(backup)) {
    final image = reference.image;
    yield (owner: reference.owner, fileName: image.fileName,
      relativePath: image.relativePath, sizeBytes: image.sizeBytes);
  }
  yield* workspaceSettingImages(backup.settings);
  yield* syncConflictWorkspaceImages(backup.syncRecords ?? const []);
}

Iterable<WorkspaceImageReference> workspaceSettingImages(Map settings) sync* {
  final theme = settings['imageTheme'];
  if (theme != null) {
    if (theme is! Map) throw const FormatException('备份背景设置格式无效。');
    final asset = WorkspaceImageAsset.fromJson(theme['asset'], folder: 'theme-backgrounds');
    if (asset != null) {
      yield (owner: '背景图', fileName: asset.name,
        relativePath: asset.path, sizeBytes: asset.sizeBytes);
    }
  }
  for (final target in AppBackgroundTarget.values) {
    final raw = settings[target.syncKey];
    if (raw == null) continue;
    if (raw is! Map || !raw.containsKey('asset')) {
      throw const FormatException('备份背景设置格式无效。');
    }
    final asset = WorkspaceImageAsset.fromJson(raw['asset'], folder: 'theme-backgrounds');
    if (asset != null) {
      yield (owner: '${target.label}背景图', fileName: asset.name,
        relativePath: asset.path, sizeBytes: asset.sizeBytes);
    }
  }
  final receipt = settings['receiptStyle'];
  if (receipt == null) return;
  if (receipt is! Map) throw const FormatException('备份小票设置格式无效。');
  final presets = receipt['presets'];
  for (final item in [receipt, if (presets is List) ...presets]) {
    if (item is! Map) throw const FormatException('备份小票预设格式无效。');
    final asset = WorkspaceImageAsset.fromJson(item['backgroundAsset'], folder: 'receipt-backgrounds');
    if (asset != null) {
      yield (owner: '小票背景', fileName: asset.name,
        relativePath: asset.path, sizeBytes: asset.sizeBytes);
    }
  }
}

/// Read live settings assets from the canonical merged records, even when a
/// browser has not yet materialized the corresponding settings in its UI.
Iterable<WorkspaceImageReference> syncCurrentWorkspaceSettingImages(
  Iterable<Map<String, dynamic>> records,
) sync* {
  final engine = SyncMergeEngine();
  for (final raw in records) {
    if (raw['kind'] != 'settings' || raw['fields'] is! Map) continue;
    final record = SyncRecord.decode(jsonEncode(raw));
    final settings = engine.materialize(record);
    if (settings != null) yield* workspaceSettingImages(settings);
  }
}

/// Conflict candidates are still live data until the user resolves them.
/// The same traversal is used by portable backups and the relay.
Iterable<WorkspaceImageReference> syncConflictWorkspaceImages(
  Iterable<Map<String, dynamic>> records,
) sync* {
  final engine = SyncMergeEngine();
  for (final raw in records) {
    final conflicts = raw['conflicts'];
    if (conflicts is! List || conflicts.isEmpty) continue;
    final record = SyncRecord.decode(jsonEncode(raw));
    if (record.kind == SyncEntityKind.order || record.kind == SyncEntityKind.product) {
      final owner = record.kind == SyncEntityKind.order ? '排单' : '成品';
      for (final image in syncConflictReferenceImages(record, engine)) {
        yield (owner: owner, fileName: image.fileName,
          relativePath: image.relativePath, sizeBytes: image.sizeBytes);
      }
    } else if (record.kind == SyncEntityKind.settings) {
      for (final conflict in record.conflicts.values) {
        if (conflict.field != 'imageTheme' && conflict.field != 'receiptStyle' &&
            !AppBackgroundTarget.values.any((target) => target.syncKey == conflict.field)) {
          continue;
        }
        yield* workspaceSettingImages({conflict.field: record.fields[conflict.field]?.value});
        for (final candidate in conflict.candidates) {
          yield* workspaceSettingImages({conflict.field: candidate.value});
        }
      }
    }
  }
}

int backupReferenceImageCount(AppBackupData backup) =>
    backupReferenceImages(backup).length;

void validateBackupForCurrentAccount({
  required AppBackupData backup,
  required String? currentAccountId,
}) {
  if (backup.syncRecords == null) {
    throw const FormatException(
      '这份备份不包含双端同步历史，不能作为完整备份恢复。'
      '请重新导出完整备份后再恢复。',
    );
  }
  final incoming = backup.accountSyncState;
  if (currentAccountId != null && incoming == null) {
    throw const FormatException('这份备份没有账号归属信息，不能覆盖当前账号。');
  }
  if (incoming != null &&
      currentAccountId != null &&
      incoming.accountId != currentAccountId) {
    throw const FormatException('这份备份属于另一个激活账号，不能导入到当前账号。');
  }
}

/// A bootstrap-only package has identity but no authoritative local settings.
bool hasRestorableWorkspaceSettings(AppBackupData? backup) =>
    backup != null &&
    backup.settings['bootstrapOnly'] != true &&
    (backup.settings.containsKey('themeMode') ||
        backup.settings.containsKey('uiStyle') ||
        backup.settings.containsKey('uiTexture') ||
        backup.settings.containsKey('features') ||
        backup.settings.keys.any((key) => key.startsWith('feature.')));

String fullBackupFileName(DateTime now) {
  String two(int value) => value.toString().padLeft(2, '0');
  return 'artist-queue-backup-'
      '${now.year}${two(now.month)}${two(now.day)}-'
      '${two(now.hour)}${two(now.minute)}.zip';
}



/// Shared native bootstrap policy. A device joining an existing account must
/// never publish placeholder defaults as a new authoritative workspace.
class WorkspaceStartupPlan {
  WorkspaceStartupPlan(AppBackupData? backup)
      : hasWorkspace = backup != null,
        bootstrapOnly = backup?.settings['bootstrapOnly'] == true,
        hasSettings = hasRestorableWorkspaceSettings(backup);

  final bool hasWorkspace;
  final bool bootstrapOnly;
  final bool hasSettings;

  bool get seedLocalWorkspace => !bootstrapOnly;
  bool get seedLocalSettings => !bootstrapOnly && (hasSettings || !hasWorkspace);

  Future<void> initializeSync(
    Future<void> Function({
      required bool seedLocalWorkspace,
      required bool seedLocalSettings,
    }) initialize,
  ) => initialize(
    seedLocalWorkspace: seedLocalWorkspace,
    seedLocalSettings: seedLocalSettings,
  );

  Future<void> resetSettingsIfNeeded({
    required Future<void> Function() resetTheme,
    required Future<void> Function() resetFeatures,
  }) async {
    if (hasSettings) return;
    await resetTheme();
    await resetFeatures();
  }
}

class WorkspaceFocusRecovery {
  const WorkspaceFocusRecovery(this.sessionId, this.cutoff);
  final String sessionId;
  final DateTime cutoff;
}

/// Restore materialized data and recover the last foreground focus cutoff
/// using the native sequence. Only the foreground-exit storage is platform-specific.
Future<WorkspaceFocusRecovery?> restoreWorkspaceStartupData({
  required AppBackupData backup,
  required OrderStore orderStore,
  required ProductStore productStore,
  required NodePresetStore nodePresetStore,
  required FocusStore focusStore,
  required Future<DateTime?> Function() readFocusExit,
  bool recoverFocus = true,
}) async {
  backup.restoreInto(
    orderStore: orderStore,
    productStore: productStore,
    nodePresetStore: nodePresetStore,
    focusStore: focusStore,
  );
  final active = focusStore.activeSession;
  if (active == null || !recoverFocus) return null;
  return WorkspaceFocusRecovery(
    active.id, await readFocusExit() ?? backup.exportedAt,
  );
}
