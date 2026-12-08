import '../../features/orders/data/order_reference_image_store.dart';
import '../../features/imports/data/screenshot_import_history.dart';
import '../../features/orders/state/order_store.dart';
import '../../features/products/state/product_store.dart';
import '../account/account_models.dart';
import '../sync/public_peer_sync_service.dart';
import '../theme/app_theme_store.dart';
import '../portability/backup_asset_rules.dart';
import '../desktop_pet/desktop_pet_manifest.dart';
import '../../features/shared/domain/receipt_style_store.dart';

PublicPeerSyncService createWorkspacePublicPeerSyncService({
  required String accountId,
  required String deviceId,
  required AccountSyncState Function() captureAccountState,
  required Future<void> Function(AccountSyncState incoming) mergeAccountState,
  required Future<List<Map<String, dynamic>>> Function() exportRecords,
  required Future<void> Function(List<Map<String, dynamic>> incoming)
      mergeRecords,
  required OrderStore orderStore,
  required ProductStore productStore,
  required OrderReferenceImageStore referenceImageStore,
  required AppThemeStore themeStore,
  required ReceiptStyleStore receiptStyleStore,
  bool Function(AccountDevice device)? shouldTargetDevice,
}) {
  const importHistory = ScreenshotImportHistory();
  final pet = DesktopPetManifest(accountId, referenceImageStore);
  return PublicPeerSyncService(
    accountId: accountId,
    deviceId: deviceId,
    captureAccountState: captureAccountState,
    mergeAccountState: mergeAccountState,
    exportRecords: exportRecords,
    mergeRecords: mergeRecords,
    exportAuxiliaryRecords: () async => [
      for (final record in await importHistory.readPriceRecords(accountId: accountId))
        {'kind': 'aux.ocr-price', 'id': record['key'], ...record},
      if (await pet.read() case final manifest?)
        {'kind': 'aux.desktop-pet', 'id': 'manifest', 'value': manifest},
    ],
    mergeAuxiliaryRecords: (records) async {
      await importHistory.mergePriceRecords(
        accountId: accountId,
        records: records.where((record) => record['kind'] == 'aux.ocr-price'),
      );
      for (final record in records) {
        if (record['kind'] == 'aux.desktop-pet') {
          await pet.merge(record['value']);
        }
      }
    },
    shouldTargetDevice: shouldTargetDevice,
    captureAssetPaths: () async => <String>{
      for (final order in orderStore.orders)
        for (final image in order.referenceImages) image.relativePath,
      for (final product in productStore.products)
        for (final image in product.referenceImages) image.relativePath,
      ...themeStore.workspaceBackgroundPaths,
      ...receiptStyleStore.workspaceAssetPaths,
      ...BackupAssetRules.desktopPetAssetPaths(await pet.read(), strict: true),
    },
    assetExists: (path) async {
      if (themeStore.workspaceBackgroundPaths.contains(path)) {
        await themeStore.refreshWorkspaceImageTheme();
        return themeStore.workspaceBackgroundAvailable(path);
      }
      if (receiptStyleStore.workspaceAssetPaths.contains(path)) {
        await receiptStyleStore.refreshWorkspaceImages();
        return receiptStyleStore.workspaceImageAvailable(path);
      }
      return referenceImageStore.assetExists(
        accountId: accountId, relativePath: path,
      );
    },
    readAsset: (path) => BackupAssetRules.isAllowedAssetPath(path)
        ? referenceImageStore.readAssetBytes(accountId: accountId, relativePath: path)
        : Future.value(null),
    writeAsset: (path, bytes) async {
      if (!BackupAssetRules.isAllowedAssetPath(path)) {
        throw const FormatException('同步素材路径无效。');
      }
      await referenceImageStore.writeAssetBytes(
        accountId: accountId, relativePath: path, bytes: bytes,
      );
      if (BackupAssetRules.isThemeBackgroundAssetPath(path)) {
        await themeStore.acceptWorkspaceBackgroundBytes(accountId, path, bytes);
      }
      if (BackupAssetRules.isReceiptBackgroundAssetPath(path)) {
        receiptStyleStore.acceptWorkspaceImageBytes(path, bytes);
      }
    },
    captureImportHistory: () => importHistory.read(accountId: accountId),
    mergeImportHistory: (fingerprints) => importHistory.markImported(
      accountId: accountId,
      fingerprints: fingerprints,
    ),
  );
}
