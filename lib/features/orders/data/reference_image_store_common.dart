import 'dart:convert';
import 'dart:math';

import '../../../core/portability/backup_asset_rules.dart';
import '../domain/queue_order.dart';

class ReferenceImageRules {
  const ReferenceImageRules._();

  static const Set<String> supportedImageExtensions = <String>{
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
    '.gif',
    '.bmp',
    '.heic',
    '.heif',
  };

  static OrderReferenceImage createMetadata({
    required String orderId,
    required String name,
    required int sizeBytes,
    required Random random,
    String? sourcePath,
  }) {
    final detectedExtension = safeExtension(name) ??
        (sourcePath == null ? null : safeExtension(sourcePath));
    if (detectedExtension != null &&
        !supportedImageExtensions.contains(detectedExtension)) {
      throw const FormatException('参考图只支持图片文件。');
    }
    final extension = detectedExtension ?? '.img';
    final now = DateTime.now();
    final id = 'ref-${now.microsecondsSinceEpoch}-'
        '${random.nextInt(0x7fffffff).toRadixString(36)}';
    return OrderReferenceImage(
      id: id,
      fileName: displayName(name, extension),
      relativePath: 'assets/order-reference-images/${orderKey(orderId)}/$id$extension',
      addedAt: now,
      sizeBytes: sizeBytes,
    );
  }

  static String orderKey(String orderId) =>
      base64Url.encode(utf8.encode(orderId)).replaceAll('=', '');

  static String? safeExtension(String value) {
    final name = value.split(RegExp(r'[\\/]')).last;
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return null;
    final extension = name.substring(dot + 1).toLowerCase();
    if (extension.length > 8 ||
        !RegExp(r'^[a-z0-9]+$').hasMatch(extension)) {
      return null;
    }
    return '.$extension';
  }

  static String displayName(String value, String extension) {
    final name = value.split(RegExp(r'[\\/]')).last.trim();
    return name.isEmpty ? '参考图$extension' : name;
  }

  static String mimeType(String fileName) {
    final extension = safeExtension(fileName)?.toLowerCase();
    return switch (extension) {
      '.jpg' || '.jpeg' => 'image/jpeg',
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      '.gif' => 'image/gif',
      '.bmp' => 'image/bmp',
      '.heic' => 'image/heic',
      '.heif' => 'image/heif',
      _ => 'application/octet-stream',
    };
  }

  static List<String> validateReferencePath(String value) {
    if (!BackupAssetRules.isReferenceAssetPath(value)) {
      throw const FormatException('参考图路径无效。');
    }
    return value.split('/');
  }

  static List<String> validateAssetPath(String value) {
    if (!BackupAssetRules.isAllowedAssetPath(value) &&
        value != 'auxiliary/desktop-pet/manifest.json') {
      throw const FormatException('本地素材路径无效。');
    }
    return value.split('/');
  }

  static bool isSafeSegment(String value) =>
      BackupAssetRules.isSafeSegment(value);
}


/// Native batch-import and cleanup sequence. Storage adapters only supply
/// the actual file copy or byte write; the transaction is shared.
Future<List<OrderReferenceImage>> importReferenceImageBatch<T>({
  required Iterable<T> picked,
  required Future<OrderReferenceImage> Function(T) importOne,
  required Future<void> Function(Iterable<OrderReferenceImage>) rollback,
  Future<void> Function()? afterImport,
  Future<void> Function(T)? releasePicked,
}) async {
  if (picked.isEmpty) return const <OrderReferenceImage>[];
  final imported = <OrderReferenceImage>[];
  try {
    for (final item in picked) {
      imported.add(await importOne(item));
    }
    if (afterImport != null) await afterImport();
    return imported;
  } catch (_) {
    await rollback(imported);
    rethrow;
  } finally {
    if (releasePicked != null) {
      for (final item in picked) {
        try {
          await releasePicked(item);
        } catch (_) {
          // Temporary picker files can be reclaimed by the OS.
        }
      }
    }
  }
}

/// Missing or malformed stale assets must never prevent normal editing.
Future<void> deleteReferenceAssetBatch({
  required Iterable<String> paths,
  required Future<void> Function(String) deletePath,
  required List<String> Function(String) validatePath,
}) async {
  for (final path in paths.toSet()) {
    try {
      validatePath(path);
      await deletePath(path);
    } catch (_) {
      // Keep processing the remaining assets.
    }
  }
}
