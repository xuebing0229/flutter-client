import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_app/core/features/app_feature_store.dart';
import 'package:flutter_app/core/sync/sync_models.dart';
import 'package:flutter_app/core/sync/sync_merge_engine.dart';
import 'package:flutter_app/core/desktop_pet/desktop_pet_manifest.dart';
import 'package:flutter_app/features/imports/data/screenshot_import_history_common.dart';
import 'package:flutter_app/core/portability/full_backup_logic.dart';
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
    expect(target.workspaceImageTheme?['imageFitMode'], 'fill');
    expect(target.imageFontColorValue, 0xFFABCDEF);

    await source.setImageFontColorValue(0xFF123456);
    await source.setImageBackgroundOpacity(0.4);
    await source.setImageBackgroundDarkBase(false);
    await source.setAppearanceMode(AppAppearanceMode.color);
    await apply(capture(source));
    expect(sourceAssets.writes, 1);
    expect(targetAssets.writes, 1);
    expect(target.workspaceBackgroundPath, path);
    expect(target.imageBackgroundBase64, image);
    expect(target.appearanceMode, AppAppearanceMode.color);
    expect(target.imageBackgroundOpacity, 0.4);
    expect(target.imageBackgroundDarkBase, isFalse);

    final reopened = _MemoryTheme(sourceAssets, saved: source.saved);
    addTearDown(reopened.dispose);
    await reopened.load();
    await reopened.bindWorkspaceImageTheme(account, migrateLegacy: true);
    expect(reopened.imageBackgroundBase64, image);
    expect(reopened.imageBackgroundOpacity, 0.4);
    expect(reopened.imageBackgroundDarkBase, isFalse);
    expect(sourceAssets.writes, 1);

    await target.bindWorkspaceImageTheme('account-other', migrateLegacy: true);
    expect(target.workspaceImageTheme, isNull);
    expect(target.imageBackgroundOpacity, 1.0);
    expect(target.imageBackgroundDarkBase, isTrue);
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

  test('retained settings cannot masquerade as an applied image theme', () async {
    final theme = _MemoryTheme(_MemoryAssets());
    final features = _MemoryFeatures();
    final pricing = PricingPresetStore();
    final receipt = ReceiptStyleStore();
    for (final store in [theme, features, pricing, receipt]) {
      addTearDown(store.dispose);
    }
    await theme.bindWorkspaceImageTheme(account, migrateLegacy: false);
    final cached = {'appearanceMode': 'image', 'imageBackgroundMode': 'glass',
      'imageFontColorValue': 0xFFABCDEF, 'asset': null};
    Map<String, dynamic> capture() => WorkspaceSettingsCodec.capture(
      themeStore: theme, featureStore: features, pricingPresetStore: pricing,
      receiptStyleStore: receipt, collectionViews: const CollectionViewPreferences(),
      desktopNavigationOpen: true, retainedSettings: {'imageTheme': cached},
    );
    expect(capture().containsKey('imageTheme'), isFalse);
    await theme.applyWorkspaceImageTheme(cached);
    expect(capture()['imageTheme'], theme.workspaceImageTheme);
    expect(theme.appearanceMode, AppAppearanceMode.image);
  });

  test('legacy synced fit settings cannot override fixed background fill', () async {
    final store = _MemoryTheme(_MemoryAssets());
    addTearDown(store.dispose);
    await store.load();
    await store.bindWorkspaceImageTheme(account, migrateLegacy: true);
    final legacy = <String, dynamic>{
      'appearanceMode': 'image',
      'imageBackgroundMode': 'glass',
      'imageFitMode': 'fit',
      'imageFontColorValue': 0xFFABCDEF,
    };
    await store.applyWorkspaceImageTheme(legacy);
    expect(store.workspaceImageTheme?['imageFitMode'], 'fill');
    expect(store.imageFontColorValue, 0xFFABCDEF);
    legacy.remove('imageFitMode');
    await store.applyWorkspaceImageTheme(legacy);
    expect(store.workspaceImageTheme?['imageFitMode'], 'fill');
  });

  test('scoped backgrounds persist and sync independently with legacy fallback', () async {
    final sourceAssets = _MemoryAssets();
    final targetAssets = _MemoryAssets();
    final source = _MemoryTheme(sourceAssets);
    final target = _MemoryTheme(targetAssets);
    addTearDown(source.dispose);
    addTearDown(target.dispose);
    const mobile = AppBackgroundTarget.mobile;
    const desktop = AppBackgroundTarget.desktop;
    const mobileImage = 'bW9iaWxl';
    const desktopImage = 'ZGVza3RvcA==';
    await source.bindWorkspaceImageTheme(account, migrateLegacy: false);
    await target.bindWorkspaceImageTheme(account, migrateLegacy: false);
    await source.setImageBackground(base64: image, name: 'legacy.png');
    await source.setImageBackgrounds({
      mobile: (base64: mobileImage, name: 'mobile.png'),
    });
    expect(source.imageBackgroundFor(mobile), mobileImage);
    expect(source.imageBackgroundFor(desktop), image);
    await source.setImageBackgrounds({
      desktop: (base64: desktopImage, name: 'desktop.png'),
    });
    expect(source.imageBackgroundFor(mobile), mobileImage);
    expect(source.imageBackgroundFor(desktop), desktopImage);
    final descriptors = source.workspaceScopedBackgrounds;
    expect(descriptors.keys.toSet(), {mobile.syncKey, desktop.syncKey});
    expect(jsonEncode(descriptors), isNot(contains(mobileImage)));
    final settings = {'imageTheme': source.workspaceImageTheme, ...descriptors};
    await target.applyWorkspaceImageTheme(settings['imageTheme']);
    await target.applyWorkspaceScopedBackgrounds(settings);
    expect(target.hasPendingWorkspaceBackgrounds, isTrue);
    expect(target.imageBackgroundFor(mobile), isNull);
    expect(target.imageBackgroundFor(desktop), isNull);
    final references = workspaceSettingImages(settings).toList();
    expect(references, hasLength(2));
    expect(source.workspaceBackgroundPaths, references.map((r) => r.relativePath).toSet());
    expect(target.workspaceBackgroundPaths, source.workspaceBackgroundPaths);
    expect(target.workspaceBackgroundPaths.every(target.workspaceBackgroundAvailable), isFalse);
    for (final reference in references) {
      await targetAssets.writeAssetBytes(
        accountId: account, relativePath: reference.relativePath,
        bytes: (await sourceAssets.readAssetBytes(
          accountId: account, relativePath: reference.relativePath,
        ))!,
      );
    }
    await target.refreshWorkspaceImageTheme();
    expect(target.hasPendingWorkspaceBackgrounds, isFalse);
    expect(target.workspaceBackgroundPaths.every(target.workspaceBackgroundAvailable), isTrue);
    expect(target.imageBackgroundFor(mobile), mobileImage);
    expect(target.imageBackgroundFor(desktop), desktopImage);

    await source.setImageBackgrounds({
      mobile: (base64: image, name: 'new-mobile.png'),
    });
    expect(source.workspaceScopedBackgrounds[desktop.syncKey],
        descriptors[desktop.syncKey]);
    expect(source.imageBackgroundFor(desktop), desktopImage);
    final reopened = _MemoryTheme(sourceAssets, saved: source.saved);
    addTearDown(reopened.dispose);
    await reopened.load();
    await reopened.bindWorkspaceImageTheme(account, migrateLegacy: false);
    expect(reopened.imageBackgroundFor(mobile), image);
    expect(reopened.imageBackgroundFor(desktop), desktopImage);

    await source.clearImageBackground();
    await target.applyWorkspaceImageTheme(source.workspaceImageTheme);
    await target.applyWorkspaceScopedBackgrounds(source.workspaceScopedBackgrounds);
    expect(target.hasAnyImageBackground, isFalse);
    expect(target.hasPendingWorkspaceBackgrounds, isFalse);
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

  test('receipt legacy images migrate and presets share one durable asset', () async {
    final sourceAssets = _MemoryAssets();
    final targetAssets = _MemoryAssets();
    final source = ReceiptStyleStore(accountId: account, assets: sourceAssets);
    final target = ReceiptStyleStore(accountId: account, assets: targetAssets);
    addTearDown(source.dispose);
    addTearDown(target.dispose);
    await source.applyJson({
      'fontColorValue': 0xFF123456,
      'backgroundImageBase64': image,
      'backgroundImageName': 'receipt.png',
      'presets': [{
        'id': 'old-preset', 'name': '旧预设', 'fontColorValue': 0xFFABCDEF,
        'backgroundImageBase64': image, 'backgroundImageName': 'receipt.png',
      }],
    });
    final path = source.workspaceAssetPaths.single;
    expect(sourceAssets.writes, 1);
    expect(jsonEncode(source.toJson()), isNot(contains(image)));
    expect(source.presets.single.toJson()['backgroundImageBase64'], image);
    final original = source.toJson();
    await target.applyJson(original);
    expect(target.backgroundPending, isTrue);
    expect(target.presets.single.backgroundPending, isTrue);
    expect(target.toJson(), original);

    final bytes = (await sourceAssets.readAssetBytes(accountId: account, relativePath: path))!;
    await targetAssets.writeAssetBytes(accountId: account, relativePath: path, bytes: bytes);
    await target.refreshWorkspaceImages();
    expect(target.backgroundImageBase64, image);
    expect(target.presets.single.backgroundImageBase64, image);
    expect(target.hasPendingWorkspaceImages, isFalse);
    target.applyPreset('old-preset');
    target.setFontColorValue(0xFF000000);
    target.saveCurrentPreset('新预设', resolvedHeaderText: '工作室');
    expect(target.workspaceAssetPaths, {path});
    expect(targetAssets.writes, 1);
    final backup = AppBackupData(exportedAt: DateTime.now(),
      orders: const [], products: const [], nodePresets: const [],
      settings: {'receiptStyle': target.toJson()},
    );
    expect(backupAssetPaths(backup), {path});
    final exported = await collectBackupExportReferenceAssets<Uint8List>(
      backup: backup, readAsset: (p) => targetAssets.readAssetBytes(accountId: account, relativePath: p),
      assetSize: (bytes) async => bytes.length,
    );
    expect(exported.keys.toSet(), {path});
    expect(await encodeFullBackupZip(backup: backup, readAsset: (p) async => exported[p]), isNotEmpty);
    target.clearBackgroundImage();
    expect(target.backgroundImageBase64, isNull);
    expect(target.workspaceAssetPaths, {path}, reason: 'saved presets still reference the file');
  });

  test('timestamped price records preserve newest confirmed price and backup', () {
    final memory = ScreenshotPriceMemory();
    memory.addRecord({'key': 'order|橱窗', 'price': 120, 'updatedAt': 10});
    memory.addRecord({'key': 'order|橱窗', 'price': 100, 'updatedAt': 9});
    memory.addRecord({'key': 'order|另一个', 'price': 50, 'updatedAt': 12});
    expect(memory.prices, {'order|橱窗': 120.0, 'order|另一个': 50.0});
    final backup = withFullBackupMetadata(AppBackupData(
      exportedAt: DateTime.now(), orders: const [], products: const [], nodePresets: const [],
    ), screenshotPriceMemory: memory.records);
    expect(parseScreenshotPriceMemory(AppBackupData.decode(backup.encode())), memory.records);
    memory.addRecord({'key': 'order|橱窗', 'price': 180, 'updatedAt': 13});
    expect(memory.prices['order|橱窗'], 180.0);
  });

  test('desktop pet manifest keeps the newer revision and all asset paths', () async {
    final assets = _MemoryAssets();
    final store = DesktopPetManifest(account, assets);
    Map<String, dynamic> manifest(int day, String path) => {
      'schema': 1, 'syncRevision': DateTime.utc(2026, 12, day).toIso8601String(),
      'presets': [{'id': 'pet', 'name': '桌宠', 'imageA': path}],
    };
    const current = 'desktop-pet/presets/pet/imageA-rev2.png';
    await store.merge(manifest(2, current));
    await store.merge(manifest(1, 'desktop-pet/presets/pet/imageA-rev1.png'));
    expect(await store.read(), manifest(2, current));
    expect(assets.writes, 1);
    final backup = withFullBackupMetadata(AppBackupData(
      exportedAt: DateTime.now(), orders: const [], products: const [], nodePresets: const [],
    ), desktopPetBackup: await store.read());
    expect(backupAssetPaths(backup), {current});
  });

  test('unsupported desktop pet switch is retained rather than disabled', () async {
    final features = _MemoryFeatures();
    final theme = _MemoryTheme(_MemoryAssets());
    final pricing = PricingPresetStore();
    final receipt = ReceiptStyleStore();
    for (final store in [features, theme, pricing, receipt]) {
      addTearDown(store.dispose);
    }
    final overrides = <AppFeature, bool>{AppFeature.desktopPet: false};
    await WorkspaceSettingsCodec.apply(
      settings: {'feature.desktopPet': true},
      themeStore: theme, featureStore: features, pricingPresetStore: pricing,
      receiptStyleStore: receipt, collectionViews: const CollectionViewPreferences(),
      desktopNavigationOpen: true, passthroughFeatures: overrides.keys.toSet(),
      onPassthroughFeature: (feature, value) => overrides[feature] = value,
    );
    expect(features.enabled(AppFeature.desktopPet), isFalse);
    expect(WorkspaceSettingsCodec.capture(
      themeStore: theme, featureStore: features, pricingPresetStore: pricing,
      receiptStyleStore: receipt, collectionViews: const CollectionViewPreferences(),
      desktopNavigationOpen: true, featureOverrides: overrides,
    )['feature.desktopPet'], isTrue);
  });

  test('full backup preserves both unresolved theme and receipt image candidates', () async {
    const paths = [
      'assets/theme-backgrounds/a.img', 'assets/theme-backgrounds/b.img',
      'assets/receipt-backgrounds/a.img', 'assets/receipt-backgrounds/b.img',
    ];
    Map<String, dynamic> descriptor(String path) => {'path': path, 'name': 'image.png', 'sizeBytes': 3};
    Map<String, dynamic> settings(int index) => {
      'id': 'app',
      'imageTheme': {'asset': descriptor(paths[index])},
      'receiptStyle': {'backgroundAsset': descriptor(paths[index + 2]), 'presets': []},
    };
    final engine = SyncMergeEngine();
    final initial = <String, dynamic>{'id': 'app', 'imageTheme': null, 'receiptStyle': null};
    final base = SyncRecord.bootstrap(kind: SyncEntityKind.settings, id: 'app',
      values: initial, deviceId: 'seed').copyWith(accountId: account);
    final left = engine.applyLocalSnapshot(record: base, previousValues: initial,
      nextValues: settings(0), deviceId: 'phone');
    final right = engine.applyLocalSnapshot(record: base, previousValues: initial,
      nextValues: settings(1), deviceId: 'desktop');
    final merged = engine.merge(left, right);
    expect(merged.conflicts.length, 2);
    final backup = AppBackupData(exportedAt: DateTime.now(), orders: const [],
      products: const [], nodePresets: const [], settings: settings(0),
      syncRecords: [merged.toJson()]);
    expect(backupAssetPaths(backup), paths.toSet());
    final assets = {for (final path in paths) path: Uint8List.fromList([1, 2, 3])};
    final collected = await collectBackupExportReferenceAssets<Uint8List>(
      backup: backup, readAsset: (p) async => assets[p],
      assetSize: (bytes) async => bytes.length,
    );
    expect(collected.keys.toSet(), paths.toSet());
    await validateBackupReferencedAssets(backup: backup, archivedAssetPaths: paths.toSet(),
      assetSize: (p) async => assets[p]?.length);
    assets.remove(paths[1]);
    await expectLater(collectBackupExportReferenceAssets<Uint8List>(
      backup: backup, readAsset: (p) async => assets[p],
      assetSize: (bytes) async => bytes.length,
    ), throwsStateError);
  });

  test('a malformed background path is rejected', () {
    expect(() => WorkspaceImageAsset.fromJson({
      'path': 'assets/theme-backgrounds/../background.img',
      'name': 'background.png', 'sizeBytes': 5,
    }, folder: 'theme-backgrounds'), throwsFormatException);
  });
}
