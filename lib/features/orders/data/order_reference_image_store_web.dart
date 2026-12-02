import 'dart:math';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

import '../../../core/web/web_platform_bridge.dart';

import '../domain/queue_order.dart';
import 'reference_image_store_common.dart';

class OrderReferenceImageStore {
  final Random _random = Random.secure();

  Future<List<OrderReferenceImage>> pickAndImport({
    required String accountId,
    required String orderId,
  }) async {
    const typeGroup = XTypeGroup(
      label: '图片',
      extensions: <String>[
        'png',
        'jpg',
        'jpeg',
        'webp',
        'gif',
        'bmp',
        'heic',
        'heif',
      ],
    );
    final files = await openFiles(
      acceptedTypeGroups: const <XTypeGroup>[typeGroup],
    );
    final imported = await importReferenceImageBatch<XFile>(
      picked: files,
      importOne: (file) async {
        final bytes = await file.readAsBytes();
        final metadata = ReferenceImageRules.createMetadata(
          orderId: orderId, name: file.name,
          sizeBytes: bytes.length, random: _random,
        );
        await writeAssetBytes(
          accountId: accountId, relativePath: metadata.relativePath, bytes: bytes,
        );
        return metadata;
      },
      rollback: (images) => deleteImages(accountId: accountId, images: images),
    );
    return List<OrderReferenceImage>.unmodifiable(imported);
  }

  Future<bool> exists({
    required String accountId,
    required OrderReferenceImage image,
  }) async {
    try {
      ReferenceImageRules.validateReferencePath(image.relativePath);
      return (await readAssetBytes(
        accountId: accountId, relativePath: image.relativePath,
      )) != null;
    } catch (_) {
      return false;
    }
  }

  Future<bool> assetExists({
    required String accountId,
    required String relativePath,
  }) async {
    ReferenceImageRules.validateAssetPath(relativePath);
    return webAssetExists(_assetKey(accountId, relativePath));
  }

  Future<Uint8List?> readAssetBytes({
    required String accountId,
    required String relativePath,
  }) async {
    ReferenceImageRules.validateAssetPath(relativePath);
    return webAssetRead(_assetKey(accountId, relativePath));
  }

  Future<void> writeAssetBytes({
    required String accountId,
    required String relativePath,
    required Uint8List bytes,
  }) async {
    ReferenceImageRules.validateAssetPath(relativePath);
    await webAssetWrite(_assetKey(accountId, relativePath), bytes);
  }

  Future<void> deleteImages({
    required String accountId,
    required Iterable<OrderReferenceImage> images,
    bool requestScan = true,
  }) async {
    await deleteReferenceAssetBatch(
      paths: images.map((image) => image.relativePath),
      validatePath: ReferenceImageRules.validateReferencePath,
      deletePath: (path) => webAssetDelete(_assetKey(accountId, path)),
    );
  }

  Future<void> deleteAssetPaths({
    required String accountId,
    required Iterable<String> relativePaths,
  }) async {
    await deleteReferenceAssetBatch(
      paths: relativePaths,
      validatePath: ReferenceImageRules.validateAssetPath,
      deletePath: (path) => webAssetDelete(_assetKey(accountId, path)),
    );
  }

  Future<void> clearAccountAssets(String accountId) async {
    // The store is shared by every browser-local account. Account-wide cleanup
    // stays explicit so one account can never clear another account's assets.
  }

  Future<bool> exportImage({
    required String accountId,
    required OrderReferenceImage image,
  }) async {
    final bytes = await readAssetBytes(
      accountId: accountId,
      relativePath: image.relativePath,
    );
    if (bytes == null) {
      throw StateError('参考图文件还没有导入到当前网页。');
    }
    webDownloadBytes(
      fileName: image.fileName,
      bytes: bytes,
      mimeType: ReferenceImageRules.mimeType(image.fileName),
    );
    return true;
  }

  String _assetKey(String accountId, String relativePath) =>
      '$accountId\u0000$relativePath';

}
