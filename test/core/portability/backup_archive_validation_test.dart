import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_app/core/portability/backup_archive_validation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/core/portability/app_backup_data.dart';
import 'package:flutter_app/features/orders/domain/queue_order.dart';

void main() {
  AppBackupData backupWithImage(String path) => AppBackupData(
    exportedAt: DateTime(2026, 1, 1),
    orders: [
      QueueOrder(
        id: 'order', platform: CommissionPlatform.offline,
        title: 'test', clientName: '', deadline: null,
        nodePresetId: 'preset',
        nodePresetSnapshot: const NodePreset(
          id: 'preset', name: 'test', nodes: [
            NodeDefinition(
              id: 'draft', name: '草图', iconKey: 'edit',
              colorValue: 0xFF777777, progressPercent: 20,
            ),
          ],
        ),
        currentNodeId: notStartedNodeId,
        referenceImages: [
          OrderReferenceImage(id: 'ref', fileName: 'ref.png',
              relativePath: path, addedAt: DateTime(2026, 1, 1), sizeBytes: 4),
        ],
      ),
    ],
    products: const [], nodePresets: const [],
  );

  test('shared export accepts complete images and rejects unsafe or incomplete assets', () async {
    const path = 'assets/order-reference-images/order/ref.png';
    final backup = backupWithImage(path);
    Future<Map<String, List<int>>> collect(AppBackupData input, List<int>? bytes) =>
        collectBackupExportReferenceAssets<List<int>>(
          backup: input,
          readAsset: (_) async => bytes,
          assetSize: (asset) async => asset.length,
        );
    expect(await collect(backup, [1, 2, 3, 4]), {path: [1, 2, 3, 4]});
    await expectLater(collect(backup, null), throwsStateError);
    await expectLater(collect(backup, [1]), throwsStateError);
    await expectLater(collect(backupWithImage('../ref.png'), [1, 2, 3, 4]),
        throwsFormatException);
  });

  test('one archive writer collects all files before writing and reads them back', () async {
    const ref = 'assets/order-reference-images/order/ref.png';
    const pet = 'desktop-pet/presets/pet/imageA.png';
    final original = backupWithImage(ref);
    final backup = AppBackupData(
      exportedAt: original.exportedAt, orders: original.orders,
      products: original.products, nodePresets: original.nodePresets,
      settings: const {
        'desktopPetBackup': {
          'schema': 1, 'presets': [{'imageA': pet}],
        },
      },
    );
    final archive = Archive();
    Future<void> write(List<int>? petBytes) => writeFullBackupArchive<List<int>>(
      backup: backup,
      readReferenceAsset: (_) async => [1, 2, 3, 4],
      readDesktopPetAsset: (_) async => petBytes,
      assetSize: (bytes) async => bytes.length,
      writeManifest: (path, source) async {
        final bytes = utf8.encode(source);
        archive.addFile(ArchiveFile(path, bytes.length, bytes));
      },
      writeAsset: (path, bytes) async {
        archive.addFile(ArchiveFile(path, bytes.length, bytes));
      },
    );
    await expectLater(write(null), throwsStateError);
    expect(archive.isEmpty, isTrue);
    await write([5, 6]);
    final index = indexBackupArchive(archive);
    final result = await readValidatedBackupArchive(
      index: index, readManifest: () async => utf8.decode(index.manifest.content),
      assetSize: (path) async => index.files[path]?.content.length,
    );
    expect(result.backup.orders.single.id, 'order');
    expect(result.assetPaths, {ref, pet});
  });

  ArchiveFile file(String name) {
    final bytes = utf8.encode('test');
    return ArchiveFile(name, bytes.length, bytes);
  }

  test('archive index accepts only the manifest and supported assets', () {
    final archive = Archive()
      ..addFile(file('backup.json'))
      ..addFile(file('assets/order-reference-images/order/ref.png'));
    final index = indexBackupArchive(archive);
    expect(index.manifest.name, 'backup.json');
    expect(index.referencePaths, {'assets/order-reference-images/order/ref.png'});
  });

  test('archive index rejects unsafe paths and unknown files', () {
    for (final path in ['../backup.json', 'other.txt', 'assets/order-reference-images/../ref.png']) {
      final archive = Archive()
        ..addFile(file('backup.json'))
        ..addFile(file(path));
      expect(() => indexBackupArchive(archive), throwsFormatException);
    }
  });
}
