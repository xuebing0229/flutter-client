import 'dart:io';
import 'dart:convert';
import 'package:flutter_app/core/desktop_pet/desktop_pet_service_native.dart';
import 'package:flutter_app/features/imports/data/screenshot_import_history_native.dart';

import 'package:file_selector/file_selector.dart';

import 'package:archive/archive_io.dart';
import 'package:flutter_app/core/portability/app_backup_data.dart';
import 'package:flutter_app/core/portability/backup_archive_validation.dart';
import 'package:flutter_app/core/portability/web_backup_reader.dart';
import 'package:flutter_app/core/portability/data_portability_file_bridge.dart';
import 'package:flutter_app/core/portability/full_backup_bundle_service.dart';
import 'package:flutter_app/core/sync/sync_record_store.dart';
import 'package:flutter_app/features/orders/domain/queue_order.dart';
import 'package:flutter_app/features/products/domain/finished_product.dart';
import 'package:flutter_test/flutter_test.dart';

class _TemporaryRecordStore extends SyncRecordStore {
  _TemporaryRecordStore(this.directory);

  final Directory directory;

  @override
  Future<Directory> rootDirectory(String accountId) async {
    await directory.create(recursive: true);
    return directory;
  }
}

class _PickingFileBridge extends DataPortabilityFileBridge {
  _PickingFileBridge(this.picked);

  final PickedBackupFile picked;

  @override
  Future<PickedBackupFile?> pickBackupFile() async => picked;
}

class _CapturingFileBridge extends DataPortabilityFileBridge {
  _CapturingFileBridge(this.destination);

  final File destination;

  @override
  Future<bool> exportLocalFile({
    required String sourcePath,
    required String fileName,
    String mimeType = 'application/octet-stream',
  }) async {
    await destination.parent.create(recursive: true);
    await File(sourcePath).copy(destination.path);
    return true;
  }
}

void main() {
  late Directory temporary;
  late Directory syncRoot;
  late File exportedFile;

  const preset = NodePreset(
    id: 'preset',
    name: '默认',
    nodes: <NodeDefinition>[
      NodeDefinition(
        id: 'draft',
        name: '草图',
        iconKey: 'edit',
        colorValue: 0xFF777777,
        progressPercent: 20,
      ),
    ],
  );

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'guild-full-backup-test-',
    );
    syncRoot = Directory('${temporary.path}/sync-v1');
    await syncRoot.create(recursive: true);
    exportedFile = File('${temporary.path}/captured-backup.zip');
  });

  tearDown(() async {
    if (await temporary.exists()) {
      await temporary.delete(recursive: true);
    }
  });

  AppBackupData backupWithImage({required int sizeBytes}) {
    final image = OrderReferenceImage(
      id: 'ref-1',
      fileName: '参考.png',
      relativePath: 'assets/order-reference-images/b3JkZXItMQ/ref-1.png',
      addedAt: DateTime.utc(2026, 10, 6, 1),
      sizeBytes: sizeBytes,
    );
    return AppBackupData(
      exportedAt: DateTime.utc(2026, 10, 6, 2),
      orders: <QueueOrder>[
        QueueOrder(
          id: 'order-1',
          platform: CommissionPlatform.mihuashi,
          title: '测试排单',
          clientName: '测试',
          deadline: null,
          nodePresetId: preset.id,
          nodePresetSnapshot: preset,
          currentNodeId: 'draft',
          referenceImages: <OrderReferenceImage>[image],
        ),
      ],
      products: const [],
      nodePresets: const <NodePreset>[preset],
      syncRecords: const <Map<String, dynamic>>[],
    );
  }

  test('full backup zip contains and restores reference image originals', () async {
    final bytes = <int>[1, 2, 3, 4, 5, 6, 7, 8];
    final asset = File(
      '${syncRoot.path}/assets/order-reference-images/b3JkZXItMQ/ref-1.png',
    );
    await asset.parent.create(recursive: true);
    await asset.writeAsBytes(bytes, flush: true);

    final service = FullBackupBundleService(
      syncRecordStore: _TemporaryRecordStore(syncRoot),
      fileBridge: _CapturingFileBridge(exportedFile),
    );
    final backup = backupWithImage(sizeBytes: bytes.length);

    expect(
      await service.exportFullBackup(
        accountId: 'account',
        backup: backup,
        fileName: 'backup.zip',
      ),
      isTrue,
    );
    expect(await exportedFile.exists(), isTrue);

    final imported = await service.readBackupFile(
      exportedFile,
      displayName: 'backup.zip',
    );
    try {
      expect(imported.includesBundledAssets, isTrue);
      expect(imported.backup.orders.single.title, '测试排单');

      final restoredAsset = File(
        '${imported.extractedDirectory!.path}/'
        'assets/order-reference-images/b3JkZXItMQ/ref-1.png',
      );
      expect(await restoredAsset.readAsBytes(), bytes);
    } finally {
      await imported.dispose();
    }
  });

  test('native and browser ZIPs are readable by both original adapters', () async {
    final original = backupWithImage(sizeBytes: 4);
    const petPath = 'desktop-pet/presets/pet/imageA.png';
    final backup = AppBackupData(
      exportedAt: original.exportedAt, orders: original.orders,
      products: original.products, nodePresets: original.nodePresets,
      syncRecords: original.syncRecords,
      settings: const {
        'desktopPetBackup': {
          'schema': 1, 'presets': [{'id': 'pet', 'name': 'pet', 'imageA': petPath}],
        },
      },
    );
    final imagePath = backup.orders.single.referenceImages.single.relativePath;
    final image = File('${syncRoot.path}/$imagePath');
    await image.parent.create(recursive: true);
    await image.writeAsBytes([1, 2, 3, 4]);
    final pet = File('${temporary.path}/pet.png');
    await pet.writeAsBytes([5, 6, 7]);
    final native = FullBackupBundleService(
      syncRecordStore: _TemporaryRecordStore(syncRoot),
      fileBridge: _CapturingFileBridge(exportedFile),
    );
    expect(await native.exportFullBackup(
      accountId: 'account', backup: backup, fileName: 'backup.zip',
      bundledLocalFiles: {petPath: pet},
    ), isTrue);

    final web = await const WebBackupReader().read(
      XFile(exportedFile.path, name: 'backup.zip'),
    );
    expect(web.backup.encode(), backup.encode());
    expect(web.assets[imagePath], [1, 2, 3, 4]);
    expect(web.assets[petPath], [5, 6, 7]);

    final browserZip = await encodeFullBackupZip(
      backup: web.backup, readAsset: (path) async => web.assets[path],
    );
    final file = File('${temporary.path}/browser.zip');
    await file.writeAsBytes(browserZip);
    final restored = await native.readBackupFile(file);
    try {
      expect(restored.backup.encode(), backup.encode());
      final root = restored.extractedDirectory!.path;
      expect(await File('$root/$imagePath').readAsBytes(), [1, 2, 3, 4]);
      expect(await File('$root/$petPath').readAsBytes(), [5, 6, 7]);
    } finally {
      await restored.dispose();
    }
  });

  test('full backup carries whitelisted desktop pet art', () async {
    final petImage = File('${temporary.path}/pet-a.png');
    final bytes = <int>[7, 6, 5, 4, 3, 2, 1];
    await petImage.writeAsBytes(bytes, flush: true);

    final backup = AppBackupData(
      exportedAt: DateTime.utc(2026, 10, 16, 6),
      orders: const <QueueOrder>[],
      products: const <FinishedProduct>[],
      nodePresets: const <NodePreset>[preset],
      syncRecords: const <Map<String, dynamic>>[],
      settings: const <String, dynamic>{
        'screenshotImportHistory': ['orders|image|0'],
        'screenshotPriceMemory': [{'key': 'shop', 'price': 120, 'updatedAt': 10}],
        'desktopPetBackup': <String, dynamic>{
          'schema': 1,
          'selectedPresetId': 'pet-1',
          'presets': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'pet-1',
              'name': '团子',
              'imageA': 'desktop-pet/presets/pet-1/imageA.png',
            },
          ],
        },
      },
    );
    final service = FullBackupBundleService(
      syncRecordStore: _TemporaryRecordStore(syncRoot),
      fileBridge: _CapturingFileBridge(exportedFile),
    );

    expect(
      await service.exportFullBackup(
        accountId: 'account',
        backup: backup,
        fileName: 'backup.zip',
        bundledLocalFiles: <String, File>{
          'desktop-pet/presets/pet-1/imageA.png': petImage,
        },
      ),
      isTrue,
    );

    final imported = await service.readBackupFile(
      exportedFile,
      displayName: 'backup.zip',
    );
    try {
      final restored = File(
        '${imported.extractedDirectory!.path}/'
        'desktop-pet/presets/pet-1/imageA.png',
      );
      expect(await restored.readAsBytes(), bytes);
      expect(imported.backup.settings['desktopPetBackup'], isA<Map>());

      final store = _TemporaryRecordStore(syncRoot);
      final petSettings = DesktopPetSettings();
      addTearDown(petSettings.dispose);
      final petSync = DesktopPetAccountSync(settings: petSettings, recordStore: store);
      expect(await petSync.exportForFullBackup('account', allowLocalFallback: false), isNull);

      // The identical staging callback is used before account login and by
      // the normal Settings import. Every auxiliary record must arrive.
      await store.replacePortableRecords(
        accountId: 'account',
        records: imported.backup.syncRecords!,
        assetSourceDirectory: imported.assetDirectory,
        prepareStaging: (root) => imported.stageAuxiliary(accountId: 'account', stagingRoot: root),
        commitWorkspace: () async {
          expect(await File('${syncRoot.path}/desktop-pet/presets/pet-1/imageA.png').readAsBytes(), bytes);
          final history = Directory('${syncRoot.path}/auxiliary/screenshot-import-history-v2');
          expect(jsonDecode(await (await history.list().first as File).readAsString())['fingerprint'], 'orders|image|0');
          final priceStore = ScreenshotImportHistory(syncRecordStore: store);
          expect(await priceStore.readPriceMemory(accountId: 'account'), {'shop': 120.0});
        },
      );
      final petExport = await petSync.exportForFullBackup('account', allowLocalFallback: false);
      expect(petExport?.manifest['selectedPresetId'], 'pet-1');
      expect(await petExport!.files.values.single.readAsBytes(), bytes);
    } finally {
      await imported.dispose();
    }
  });

  test('full backup refuses to silently omit an unsynced image', () async {
    final service = FullBackupBundleService(
      syncRecordStore: _TemporaryRecordStore(syncRoot),
      fileBridge: _CapturingFileBridge(exportedFile),
    );

    expect(
      () => service.exportFullBackup(
        accountId: 'account',
        backup: backupWithImage(sizeBytes: 8),
        fileName: 'backup.zip',
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('full backup also contains finished-product reference images', () async {
    final bytes = <int>[9, 8, 7, 6];
    final image = OrderReferenceImage(
      id: 'product-ref-1',
      fileName: '成品参考.png',
      relativePath:
          'assets/order-reference-images/cHJvZHVjdC0x/product-ref-1.png',
      addedAt: DateTime.utc(2026, 10, 6, 1),
      sizeBytes: bytes.length,
    );
    final asset = File(
      '${syncRoot.path}/assets/order-reference-images/'
      'cHJvZHVjdC0x/product-ref-1.png',
    );
    await asset.parent.create(recursive: true);
    await asset.writeAsBytes(bytes, flush: true);

    final backup = AppBackupData(
      exportedAt: DateTime.utc(2026, 10, 6, 2),
      orders: const <QueueOrder>[],
      products: <FinishedProduct>[
        FinishedProduct(
          id: 'product-1',
          title: '测试成品',
          platform: CommissionPlatform.huajia,
          saleType: ProductSaleType.multiple,
          referenceImages: <OrderReferenceImage>[image],
        ),
      ],
      nodePresets: const <NodePreset>[preset],
      syncRecords: const <Map<String, dynamic>>[],
    );
    final service = FullBackupBundleService(
      syncRecordStore: _TemporaryRecordStore(syncRoot),
      fileBridge: _CapturingFileBridge(exportedFile),
    );

    expect(
      await service.exportFullBackup(
        accountId: 'account',
        backup: backup,
        fileName: 'backup.zip',
      ),
      isTrue,
    );

    final imported = await service.readBackupFile(
      exportedFile,
      displayName: 'backup.zip',
    );
    try {
      expect(imported.backup.products.single.title, '测试成品');
      final restoredAsset = File(
        '${imported.extractedDirectory!.path}/assets/order-reference-images/'
        'cHJvZHVjdC0x/product-ref-1.png',
      );
      expect(await restoredAsset.readAsBytes(), bytes);
    } finally {
      await imported.dispose();
    }
  });
  test('full backup rejects an unreferenced bundled asset', () async {
    final backup = AppBackupData(
      exportedAt: DateTime.utc(2026, 10, 6, 2),
      orders: const <QueueOrder>[],
      products: const <FinishedProduct>[],
      nodePresets: const <NodePreset>[preset],
      syncRecords: const <Map<String, dynamic>>[],
    );
    final buildRoot = await Directory.systemTemp.createTemp(
      'guild-extra-backup-',
    );
    addTearDown(() async {
      if (await buildRoot.exists()) {
        await buildRoot.delete(recursive: true);
      }
    });
    final manifest = File('${buildRoot.path}/backup.json');
    await manifest.writeAsString(backup.encode(), flush: true);
    final orphan = File('${buildRoot.path}/orphan.png');
    await orphan.writeAsBytes(<int>[1, 2, 3], flush: true);
    final crafted = File('${buildRoot.path}/crafted.zip');

    final encoder = ZipFileEncoder();
    encoder.create(crafted.path);
    try {
      await encoder.addFile(manifest, 'backup.json');
      await encoder.addFile(
        orphan,
        'assets/order-reference-images/orphan/orphan.png',
        ZipFileEncoder.store,
      );
    } finally {
      await encoder.close();
    }

    final service = FullBackupBundleService(
      syncRecordStore: _TemporaryRecordStore(syncRoot),
      fileBridge: _CapturingFileBridge(exportedFile),
    );
    expect(
      () => service.readBackupFile(crafted, displayName: 'crafted.zip'),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('未被数据清单引用'),
        ),
      ),
    );
  });


  test('temporary Android-style backup picker copy is released after reading', () async {
    final pickedFile = File('${temporary.path}/picked-backup.json');
    final backup = AppBackupData(
      exportedAt: DateTime.utc(2026, 10, 6, 2),
      orders: const <QueueOrder>[],
      products: const <FinishedProduct>[],
      nodePresets: const <NodePreset>[preset],
      syncRecords: const <Map<String, dynamic>>[],
    );
    await pickedFile.writeAsString(backup.encode(), flush: true);

    final service = FullBackupBundleService(
      syncRecordStore: _TemporaryRecordStore(syncRoot),
      fileBridge: _PickingFileBridge(
        PickedBackupFile(
          path: pickedFile.path,
          name: 'picked-backup.json',
          temporary: true,
        ),
      ),
    );

    final imported = await service.pickAndReadBackup();
    expect(imported, isNotNull);
    expect(imported!.backup.nodePresets.single.id, preset.id);
    expect(await pickedFile.exists(), isFalse);
    await imported.dispose();
  });

  test('legacy json backup remains importable but is marked without assets', () async {
    final jsonFile = File('${temporary.path}/legacy.json');
    final backup = AppBackupData(
      exportedAt: DateTime.utc(2026, 10, 6, 2),
      orders: const <QueueOrder>[],
      products: const [],
      nodePresets: const <NodePreset>[preset],
      syncRecords: const <Map<String, dynamic>>[],
    );
    await jsonFile.writeAsString(backup.encode(), flush: true);

    final service = FullBackupBundleService(
      syncRecordStore: _TemporaryRecordStore(syncRoot),
      fileBridge: _CapturingFileBridge(exportedFile),
    );
    final imported = await service.readBackupFile(
      jsonFile,
      displayName: 'legacy.json',
    );

    expect(imported.includesBundledAssets, isFalse);
    expect(imported.backup.nodePresets.single.id, preset.id);
    await imported.dispose();
  });
}
