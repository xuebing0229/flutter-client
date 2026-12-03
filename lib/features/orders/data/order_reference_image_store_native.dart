import 'dart:io';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../../../core/portability/data_portability_file_bridge.dart';
import '../../../core/storage/atomic_file.dart';
import '../../../core/sync/embedded_syncthing_bridge.dart';
import '../../../core/sync/sync_record_store.dart';
import '../domain/queue_order.dart';
import 'reference_image_store_common.dart';

class OrderReferenceImageStore {
  OrderReferenceImageStore({
    SyncRecordStore? syncRecordStore,
    DataPortabilityFileBridge fileBridge =
        const DataPortabilityFileBridge(),
    EmbeddedSyncthingBridge syncBridge = const EmbeddedSyncthingBridge(),
  }) : _syncRecordStore = syncRecordStore ?? SyncRecordStore(),
       _fileBridge = fileBridge,
       _syncBridge = syncBridge;

  final SyncRecordStore _syncRecordStore;
  final DataPortabilityFileBridge _fileBridge;
  final EmbeddedSyncthingBridge _syncBridge;
  final Random _random = Random.secure();

  Future<List<OrderReferenceImage>> pickAndImport({
    required String accountId,
    required String orderId,
  }) async {
    final picked = await _fileBridge.pickImages();
    return importReferenceImageBatch<PickedLocalImage>(
      picked: picked,
      importOne: (image) => _importOne(
        accountId: accountId, orderId: orderId, picked: image,
      ),
      rollback: (images) => deleteImages(
        accountId: accountId, images: images, requestScan: false,
      ),
      afterImport: () => _requestScan(accountId),
      releasePicked: (image) async {
        if (!image.temporary) return;
        final source = File(image.path);
        if (await source.exists()) await source.delete();
      },
    );
  }

  Future<OrderReferenceImage> _importOne({
    required String accountId,
    required String orderId,
    required PickedLocalImage picked,
  }) async {
    final source = File(picked.path);
    if (!await source.exists()) {
      throw StateError('所选参考图已经不可用，请重新选择。');
    }

    final metadata = ReferenceImageRules.createMetadata(
      orderId: orderId, name: picked.name, sourcePath: source.path,
      sizeBytes: await source.length(), random: _random,
    );
    final destination = await _localAssetFile(
      accountId: accountId, relativePath: metadata.relativePath,
    );
    await destination.parent.create(recursive: true);
    await source.copy(destination.path);
    return metadata;
  }

  Future<File> localFile({
    required String accountId,
    required OrderReferenceImage image,
  }) async {
    final segments =
        ReferenceImageRules.validateReferencePath(image.relativePath);

    final root = await _syncRecordStore.rootDirectory(accountId);
    return File(
      <String>[root.path, ...segments].join(Platform.pathSeparator),
    );
  }

  Future<bool> exists({
    required String accountId,
    required OrderReferenceImage image,
  }) async {
    try {
      return await (await localFile(
        accountId: accountId,
        image: image,
      ))
          .exists();
    } catch (_) {
      return false;
    }
  }

  Future<bool> assetExists({
    required String accountId,
    required String relativePath,
  }) async => (await _localAssetFile(
    accountId: accountId,
    relativePath: relativePath,
  )).exists();

  Future<Uint8List?> readAssetBytes({
    required String accountId,
    required String relativePath,
  }) async {
    final file = await _localAssetFile(
      accountId: accountId,
      relativePath: relativePath,
    );
    if (!await file.exists()) return null;
    return Uint8List.fromList(await file.readAsBytes());
  }

  Future<void> writeAssetBytes({
    required String accountId,
    required String relativePath,
    required Uint8List bytes,
  }) async {
    final file = await _localAssetFile(
      accountId: accountId,
      relativePath: relativePath,
    );
    await file.parent.create(recursive: true);
    if (relativePath == 'auxiliary/desktop-pet/manifest.json') {
      await atomicWriteString(file, utf8.decode(bytes));
    } else {
      await file.writeAsBytes(bytes, flush: true);
    }
    await _requestScan(accountId);
  }

  Future<File> _localAssetFile({
    required String accountId,
    required String relativePath,
  }) async {
    final segments =
        ReferenceImageRules.validateAssetPath(relativePath);
    final root = await _syncRecordStore.rootDirectory(accountId);
    return File(
      <String>[root.path, ...segments].join(Platform.pathSeparator),
    );
  }

  Future<void> deleteImages({
    required String accountId,
    required Iterable<OrderReferenceImage> images,
    bool requestScan = true,
  }) async {
    await deleteReferenceAssetBatch(
      paths: images.map((image) => image.relativePath),
      validatePath: ReferenceImageRules.validateReferencePath,
      deletePath: (path) async {
        final file = await _localAssetFile(accountId: accountId, relativePath: path);
        if (await file.exists()) await file.delete();
        final parent = file.parent;
        if (await parent.exists() &&
            await parent.list(followLinks: false).isEmpty) {
          await parent.delete();
        }
      },
    );

    if (requestScan) {
      await _requestScan(accountId);
    }
  }

  Future<void> deleteAssetPaths({
    required String accountId,
    required Iterable<String> relativePaths,
  }) async {
    await deleteReferenceAssetBatch(
      paths: relativePaths,
      validatePath: ReferenceImageRules.validateAssetPath,
      deletePath: (path) async {
        final file = await _localAssetFile(accountId: accountId, relativePath: path);
        if (await file.exists()) await file.delete();
      },
    );
    await _requestScan(accountId);
  }

  Future<bool> exportImage({
    required String accountId,
    required OrderReferenceImage image,
  }) async {
    final file = await localFile(accountId: accountId, image: image);
    if (!await file.exists()) {
      throw StateError('参考图文件还没有同步到本机。');
    }

    return _fileBridge.exportLocalFile(
      sourcePath: file.path,
      fileName: image.fileName,
      mimeType: ReferenceImageRules.mimeType(image.fileName),
    );
  }

  Future<void> _requestScan(String accountId) async {
    try {
      await _syncBridge.requestScan(accountId: accountId);
    } catch (_) {
      // The file remains inside the shared folder and will be found on the
      // next normal Syncthing scan even if an explicit scan is unavailable.
    }
  }

}
