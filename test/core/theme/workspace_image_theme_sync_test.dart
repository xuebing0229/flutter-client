import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_app/core/features/app_feature_store.dart';
import 'package:flutter_app/core/finance/pricing_preset_store.dart';
import 'package:flutter_app/core/portability/app_backup_data.dart';
import 'package:flutter_app/core/portability/backup_archive_validation.dart';
import 'package:flutter_app/core/portability/backup_restore_assets.dart';
import 'package:flutter_app/core/settings/workspace_settings_codec.dart';
import 'package:flutter_app/core/theme/app_theme_background.dart';
import 'package:flutter_app/core/portability/workspace_image_asset.dart';
import 'package:flutter_app/core/theme/app_theme_store.dart';
import 'package:flutter_app/features/orders/data/order_reference_image_store.dart';
import 'package:flutter_app/features/shared/domain/collection_view_preferences.dart';
import 'package:flutter_app/features/shared/domain/receipt_style_store.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryAssets extends OrderReferenceImageStore {
  final files = <String, Uint8List>{};
  int writes = 0;

  @override
  Future<bool> assetExists({
    required String accountId, required String relativePath,
  }) async => files.containsKey('$accountId/$relativePath');

  @override
  Future<Uint8List?> readAssetBytes({
    required String accountId, required String relativePath,
  }) async => files['$accountId/$relativePath'];

  @override
  Future<void> writeAssetBytes({
    required String accountId, required String relativePath,
    required Uint8List bytes,
  }) async {
    writes++;
    files['$accountId/$relativePath'] = Uint8List.fromList(bytes);
  }
}

class _MemoryTheme extends AppThemeStore {
  _MemoryTheme(_MemoryAssets assets, {this.saved})
      : super(backgroundAssets: assets);

  Map<String, dynamic>? saved;

  @override
  Future<Map<String, dynamic>?> readPersistedTheme() async => saved;

  @override
  Future<void> persistTheme(Map<String, dynamic> value) async {
    saved = Map.of(value);
  }
}

class _MemoryFeatures extends AppFeatureStore {
  @override
  Future<void> persistJson(Map<String, dynamic> value) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const account = 'account-image-test';
  const image = 'aW1hZ2U=';

  test('legacy background migrates once and remote metadata waits for bytes',
      () async {
    final sourceAssets = _MemoryAssets();
    final source = _MemoryTheme(sourceAssets, saved: {
      'appearanceMode': 'image', 'imageBackgroundMode': 'cover',
      'imageFitMode': 'fill', 'imageBackgroundBase64': image,
      'imageBackgroundName': 'background.png', 'imageFontColorValue': 0xFFABCDEF,
    });
    final targetAssets = _MemoryAssets();
    final target = _MemoryTheme(targetAssets);
    final features = _MemoryFeatures();
    final pricing = PricingPresetStore();
    final receipt = ReceiptStyleStore();
    for (final store in [source, target, features, pricing, receipt]) {
      addTearDown(store.dispose);
    }
    Map<String, dynamic> capture(AppThemeStore theme) =>
        WorkspaceSettingsCodec.capture(
          themeStore: theme, featureStore: features,
          pricingPresetStore: pricing, receiptStyleStore: receipt,
          collectionViews: const CollectionViewPreferences(),
          desktopNavigationOpen: true,
        );
    Future<void> apply(Map<String, dynamic> settings) async {
      await WorkspaceSettingsCodec.apply(
        settings: settings, themeStore: target, featureStore: features,
        pricingPresetStore: pricing, receiptStyleStore: receipt,
        collectionViews: const CollectionViewPreferences(),
        desktopNavigationOpen: true,
      );
    }

    await source.load();
    await source.bindWorkspaceImageTheme(account, migrateLegacy: true);
    await target.bindWorkspaceImageTheme(account, migrateLegacy: false);
    expect(capture(target).containsKey('imageTheme'), isFalse);
    final path = source.workspaceBackgroundPath!;
    expect(sourceAssets.writes, 1);
    expect(source.saved!.containsKey('imageBackgroundBase64'), isFalse);
    expect(jsonEncode(capture(source)), isNot(contains(image)));

    await apply(capture(source));
    expect(target.workspaceBackgroundPath, path);
    expect(target.hasImageBackground, isFalse);
    expect(target.workspaceImageTheme, source.workspaceImageTheme);
    await targetAssets.writeAssetBytes(
      accountId: account, relativePath: path,
      bytes: (await sourceAssets.readAssetBytes(
        accountId: account, relativePath: path,
      ))!,
    );
    await target.refreshWorkspaceImageTheme();
    expect(target.imageBackgroundBase64, image);
    expect(target.isImageThemeActive, isTrue);
    expect(target.imageBackgroundMode, AppImageBackgroundMode.cover);
    expect(target.imageFitMode, AppImageFitMode.fill);
    expect(target.imageFontColorValue, 0xFFABCDEF);

    await source.setImageFontColorValue(0xFF123456);
    await source.setAppearanceMode(AppAppearanceMode.color);
    await apply(capture(source));
    expect(sourceAssets.writes, 1);
    expect(targetAssets.writes, 1);
    expect(target.workspaceBackgroundPath, path);
    expect(target.imageBackgroundBase64, image);
    expect(target.appearanceMode, AppAppearanceMode.color);

    final reopened = _MemoryTheme(sourceAssets, saved: source.saved);
    addTearDown(reopened.dispose);
    await reopened.load();
    await reopened.bindWorkspaceImageTheme(account, migrateLegacy: true);
    expect(reopened.imageBackgroundBase64, image);
    expect(sourceAssets.writes, 1);

    await target.bindWorkspaceImageTheme('account-other', migrateLegacy: true);
    expect(target.workspaceImageTheme, isNull);
    expect(target.hasImageBackground, isFalse);
    await target.bindWorkspaceImageTheme(account, migrateLegacy: true);
    await apply(capture(source));
    expect(target.imageBackgroundBase64, image);

    await source.clearImageBackground();
    await apply(capture(source));
    expect(target.workspaceBackgroundPath, isNull);
    expect(target.hasImageBackground, isFalse);
    expect(target.workspaceImageTheme!['asset'], isNull);
  });

  test('complete backup includes the background as an ordinary workspace asset',
      () async {
    const path = 'assets/theme-backgrounds/background.img';
    final bytes = base64Decode(image);
    final backup = AppBackupData(
      exportedAt: DateTime(2026, 12, 2),
      orders: const [], products: const [], nodePresets: const [],
      settings: {
        'imageTheme': {
          'appearanceMode': 'image', 'imageBackgroundMode': 'glass',
          'imageFitMode': 'fit', 'imageFontColorValue': 0xFFFFFFFF,
          'asset': {'path': path, 'name': 'background.png', 'sizeBytes': bytes.length},
        },
      },
    );
    expect(backupAssetPaths(backup), {path});
    final assets = await collectBackupExportReferenceAssets<Uint8List>(
      backup: backup, readAsset: (p) async => p == path ? bytes : null,
      assetSize: (asset) async => asset.length,
    );
    expect(assets.keys.toSet(), {path});
    await validateBackupReferencedAssets(
      backup: backup, archivedAssetPaths: {path},
      assetSize: (p) async => p == path ? bytes.length : null,
    );
    await expectLater(
      validateBackupReferencedAssets(
        backup: backup, archivedAssetPaths: {path},
        assetSize: (_) async => null,
      ),
      throwsFormatException,
    );
    expect(await encodeFullBackupZip(
      backup: backup, readAsset: (p) async => p == path ? bytes : null,
    ), isNotEmpty);
  });

  test('a malformed background path is rejected', () {
    expect(() => WorkspaceImageAsset.fromJson({
      'path': 'assets/theme-backgrounds/../background.img',
      'name': 'background.png', 'sizeBytes': 5,
    }, folder: 'theme-backgrounds'), throwsFormatException);
  });
}
