import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../../features/orders/data/order_reference_image_store.dart';
import 'backup_asset_rules.dart';

/// One descriptor and binary storage path for workspace background images.
/// Hash only when importing image bytes: identical legacy images migrate to
/// the same path on every device, and presets can share the original file.
class WorkspaceImageAsset {
  const WorkspaceImageAsset({
    required this.path, required this.name, required this.sizeBytes,
  });

  final String path;
  final String name;
  final int sizeBytes;

  Map<String, dynamic> toJson() => {
    'path': path, 'name': name, 'sizeBytes': sizeBytes,
  };

  static WorkspaceImageAsset? fromJson(Object? raw, {required String folder}) {
    if (raw == null) return null;
    if (raw is! Map || raw['path'] is! String ||
        !BackupAssetRules.isBackgroundAssetPath(raw['path'] as String, folder) ||
        raw['name'] is! String || raw['sizeBytes'] is! int ||
        (raw['sizeBytes'] as int) <= 0) {
      throw const FormatException('背景图片素材记录无效。');
    }
    return WorkspaceImageAsset(
      path: raw['path'] as String, name: raw['name'] as String,
      sizeBytes: raw['sizeBytes'] as int,
    );
  }

  static Future<WorkspaceImageAsset> save({
    required OrderReferenceImageStore store,
    required String accountId, required String folder,
    required String base64, required String name,
  }) async {
    final bytes = base64Decode(base64);
    if (bytes.isEmpty) throw const FormatException('背景图片不能为空。');
    final hash = await Sha256().hash(bytes);
    final id = hash.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final path = 'assets/$folder/$id.img';
    if (!await store.assetExists(accountId: accountId, relativePath: path)) {
      await store.writeAssetBytes(accountId: accountId, relativePath: path, bytes: bytes);
    }
    return WorkspaceImageAsset(path: path, name: name, sizeBytes: bytes.length);
  }

  Future<String?> readBase64(OrderReferenceImageStore store, String accountId) async {
    final bytes = await store.readAssetBytes(accountId: accountId, relativePath: path);
    return bytes != null && bytes.length == sizeBytes ? base64Encode(bytes) : null;
  }
}
