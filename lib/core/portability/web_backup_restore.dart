import '../../features/imports/data/screenshot_import_history.dart';
import '../../features/orders/data/order_reference_image_store.dart';
import '../sync/workspace_restore_transaction.dart';
import '../web/web_platform_bridge.dart';
import 'app_backup_data.dart';
import 'backup_restore_assets.dart';
import 'full_backup_logic.dart';
import '../desktop_pet/desktop_pet_manifest.dart';
import 'web_backup_reader.dart';

String webWorkspaceStorageKey(String accountId) =>
    'adventurers-guild.web.workspace.v2.$accountId';

AppBackupData? readWebWorkspaceBackup(String accountId) {
  final source = webStorageGet(webWorkspaceStorageKey(accountId));
  if (source == null || source.trim().isEmpty) return null;
  return AppBackupData.decode(source);
}

Future<BackupRestoreAssets> prepareWebBackupRestoreAssets({
  required String accountId,
  required WebImportedBackup imported,
  required AppBackupData? previousBackup,
  required OrderReferenceImageStore assetStore,
  ScreenshotImportHistory historyStore = const ScreenshotImportHistory(),
}) async => BackupRestoreAssets.prepare(
  backup: imported.backup,
  previousBackup: previousBackup == null ? null : withFullBackupMetadata(
    previousBackup,
    desktopPetBackup: await DesktopPetManifest(accountId, assetStore).read(),
  ),
  includesAssets: imported.includesAssets,
  assets: imported.assets,
  readAsset: (path) => assetStore.readAssetBytes(
    accountId: accountId, relativePath: path,
  ),
  writeAsset: (path, bytes) => assetStore.writeAssetBytes(
    accountId: accountId, relativePath: path, bytes: bytes,
  ),
  deleteAssets: (paths) => assetStore.deleteAssetPaths(
    accountId: accountId, relativePaths: paths,
  ),
  readHistory: () => historyStore.read(accountId: accountId),
  replaceHistory: (values) => historyStore.replaceAll(
    accountId: accountId, fingerprints: values,
  ),
  readPrices: () => historyStore.readPriceRecords(accountId: accountId),
  replacePrices: (records) => historyStore.replacePriceRecords(
    accountId: accountId, records: records,
  ),
);

void restoreWebWorkspaceSource(String key, String? previous) {
  if (previous == null) {
    webStorageRemove(key);
  } else {
    webStorageSet(key, previous);
  }
}

/// Reuse the native restore transaction for both browser account entry routes.
Future<void> commitWebAccountPackage({
  required String accountId,
  required AppBackupData backup,
  required Future<void> Function() adoptAccount,
  BackupRestoreAssets? assets,
}) async {
  final key = webWorkspaceStorageKey(accountId);
  final previous = webStorageGet(key);
  await runWorkspaceRestoreTransaction(
    applyWorkspace: () async {
      await assets?.apply();
      webStorageSet(key, backup.encode(pretty: false));
    },
    commitSyncHistory: adoptAccount,
    rollbackWorkspace: () async {
      try {
        await assets?.rollback();
      } finally {
        restoreWebWorkspaceSource(key, previous);
      }
    },
  );
  await assets?.cleanup();
}
