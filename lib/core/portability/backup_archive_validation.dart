import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'app_backup_data.dart';
import 'backup_asset_rules.dart';
import 'full_backup_logic.dart';

class BackupArchiveIndex {
  const BackupArchiveIndex({required this.manifest, required this.files,
    required this.referencePaths});
  final ArchiveFile manifest;
  final Map<String, ArchiveFile> files;
  final Set<String> referencePaths;
}

/// Original native archive safety rules, shared by both import adapters.
BackupArchiveIndex indexBackupArchive(Archive archive) {
  ArchiveFile? manifest;
  final files = <String, ArchiveFile>{};
  final assetEntryPaths = <String>{};
  for (final entry in archive) {
    if (entry.isSymbolicLink) {
      throw const FormatException('备份中包含不允许的符号链接。');
    }

    final name = entry.name;
    if (!BackupAssetRules.isSafeArchivePath(name)) {
      throw const FormatException('备份中包含不安全的文件路径。');
    }

    if (entry.isFile) {
      if (name == BackupAssetRules.manifestFileName) {
        if (manifest != null) {
          throw const FormatException('备份中存在重复的 backup.json。');
        }
        manifest = entry;
        continue;
      }
      if (files.containsKey(name)) {
        throw FormatException('备份中存在重复文件：$name');
      }
      files[name] = entry;
      if (BackupAssetRules.isWorkspaceImageAssetPath(name)) {
        assetEntryPaths.add(name);
      } else if (!BackupAssetRules.isDesktopPetAssetPath(name)) {
        throw FormatException('备份中包含未知文件：$name');
      }
    } else if (name != 'assets' &&
        name != 'assets/' &&
        name != 'desktop-pet' &&
        name != 'desktop-pet/' &&
        !name.startsWith('assets/order-reference-images') &&
        name != 'assets/theme-backgrounds' &&
        name != 'assets/theme-backgrounds/' &&
        name != 'assets/receipt-backgrounds' &&
        name != 'assets/receipt-backgrounds/' &&
        !name.startsWith('desktop-pet/presets')) {
      throw FormatException('备份中包含未知目录：$name');
    }
  }

  if (manifest == null) {
    throw const FormatException('完整备份缺少 backup.json 数据清单。');
  }

  return BackupArchiveIndex(manifest: manifest, files: files,
      referencePaths: assetEntryPaths);
}

/// Validate the desktop-pet manifest against the same archive index on all
/// platforms, before a restore can mutate workspace data.
Set<String> validateBackupDesktopPetAssets({
  required AppBackupData backup,
  required Set<String> archivedFilePaths,
}) {
  final paths = BackupAssetRules.desktopPetAssetPaths(
    backup.settings['desktopPetBackup'], strict: true,
  );
  for (final path in paths) {
    if (!archivedFilePaths.contains(path)) {
      throw FormatException('桌宠备份缺少素材：$path');
    }
  }
  return paths;
}

Future<void> validateBackupReferencedAssets({
  required AppBackupData backup,
  required Future<int?> Function(String path) assetSize,
  required Set<String> archivedAssetPaths,
}) async {
  final paths = <String>{};

  for (final image in backupWorkspaceImages(backup)) {
    final owner = image.owner;
    final relativePath = image.relativePath;
    final validPath = switch (owner) {
      '背景图' => BackupAssetRules.isThemeBackgroundAssetPath(relativePath),
      '小票背景' => BackupAssetRules.isReceiptBackgroundAssetPath(relativePath),
      _ => BackupAssetRules.isReferenceAssetPath(relativePath),
    };
    if (!validPath) {
      throw FormatException(
        '$owner“${image.fileName}”包含无效参考图路径：$relativePath',
      );
    }
    if (!paths.add(relativePath)) continue;

    final size = await assetSize(relativePath);
    if (size == null) {
      throw FormatException(
        '完整备份缺少${owner == '小票背景' ? '小票背景' : owner == '背景图' ? '背景图' : '参考图'}原文件：${image.fileName}',
      );
    }
    if (size != image.sizeBytes) {
      throw FormatException(
        '完整备份中的${owner == '小票背景' ? '小票背景' : owner == '背景图' ? '背景图' : '参考图'}文件损坏：${image.fileName}',
      );
    }
  }

  final extraPaths = archivedAssetPaths.difference(paths);
  if (extraPaths.isNotEmpty) {
    final preview = (extraPaths.toList()..sort()).take(3).join('、');
    throw FormatException(
      '完整备份包含未被数据清单引用的参考图文件：$preview'
      '${extraPaths.length > 3 ? ' 等 ${extraPaths.length} 个' : ''}',
    );
  }
}



/// Native export validation, also used by the browser. The asset adapter keeps
/// the native ZIP writer streaming files instead of loading them into memory.
Future<Map<String, T>> collectBackupExportReferenceAssets<T extends Object>({
  required AppBackupData backup,
  required Future<T?> Function(String path) readAsset,
  required Future<int> Function(T asset) assetSize,
}) async {
  final result = <String, T>{};
  final missing = <String>[];

  for (final image in backupWorkspaceImages(backup)) {
    final owner = image.owner;
    final relativePath = image.relativePath;
    final validPath = switch (owner) {
      '背景图' => BackupAssetRules.isThemeBackgroundAssetPath(relativePath),
      '小票背景' => BackupAssetRules.isReceiptBackgroundAssetPath(relativePath),
      _ => BackupAssetRules.isReferenceAssetPath(relativePath),
    };
    if (!validPath) {
      throw FormatException(
        '$owner“${image.fileName}”包含无效参考图路径：$relativePath',
      );
    }
    final asset = await readAsset(relativePath);
    if (asset == null) {
      missing.add('$owner：${image.fileName}');
      continue;
    }
    if (await assetSize(asset) != image.sizeBytes) {
      throw StateError(
        '${owner == '小票背景' ? '小票背景' : owner == '背景图' ? '背景图' : '参考图'}“${image.fileName}”文件大小与记录不一致，'
        '请等待设备同步稳定后再导出。',
      );
    }
    result[relativePath] = asset;
  }
  if (missing.isNotEmpty) {
    final preview = missing.take(3).join('、');
    throw StateError(
      '还有 ${missing.length} 张图片尚未同步到本机'
      '（$preview${missing.length > 3 ? ' 等' : ''}），'
      '完整备份已取消。请等图片同步完成后再试。',
    );
  }
  return result;
}


/// Shared complete-backup export sequence. Native callers stream files from
/// disk; browser callers supply bytes. Both write the same validated manifest
/// and asset paths, without forcing native exports to buffer the entire ZIP.
Future<void> writeFullBackupArchive<T extends Object>({
  required AppBackupData backup,
  required Future<T?> Function(String path) readReferenceAsset,
  required Future<T?> Function(String path) readDesktopPetAsset,
  required Future<int> Function(T asset) assetSize,
  required Future<void> Function(String path, String source) writeManifest,
  required Future<void> Function(String path, T asset) writeAsset,
  Iterable<String> additionalDesktopPetPaths = const [],
}) async {
  final assets = await collectBackupExportReferenceAssets<T>(
    backup: backup, readAsset: readReferenceAsset, assetSize: assetSize,
  );
  final petPaths = BackupAssetRules.desktopPetAssetPaths(
    backup.settings['desktopPetBackup'], strict: true,
  );
  for (final path in additionalDesktopPetPaths) {
    if (!BackupAssetRules.isDesktopPetAssetPath(path)) {
      throw FormatException('完整备份包含不允许的本机文件路径：$path');
    }
  }
  for (final path in {...petPaths, ...additionalDesktopPetPaths}) {
    final asset = await readDesktopPetAsset(path);
    if (asset == null) {
      throw StateError('桌宠素材“$path”原文件缺失，无法生成完整备份。');
    }
    assets[path] = asset;
  }
  await writeManifest(BackupAssetRules.manifestFileName, backup.encode());
  for (final entry in assets.entries) {
    await writeAsset(entry.key, entry.value);
  }
}

/// Common manifest and referenced-asset validation after platform extraction.
Future<({AppBackupData backup, Set<String> assetPaths})> readValidatedBackupArchive({
  required BackupArchiveIndex index,
  required Future<String> Function() readManifest,
  required Future<int?> Function(String path) assetSize,
}) async {
  final backup = AppBackupData.decode(await readManifest());
  final petPaths = validateBackupDesktopPetAssets(
    backup: backup, archivedFilePaths: index.files.keys.toSet(),
  );
  await validateBackupReferencedAssets(
    backup: backup, archivedAssetPaths: index.referencePaths, assetSize: assetSize,
  );
  return (backup: backup, assetPaths: {...index.referencePaths, ...petPaths});
}

bool isLegacyJsonBackup(String name) {
  final lower = name.toLowerCase();
  if (lower.endsWith('.json')) return true;
  if (lower.endsWith('.zip')) return false;
  throw const FormatException('请选择 .zip 完整备份或旧版 .json 备份。');
}


/// Browser byte adapter for the shared export workflow, also exercised by
/// cross-platform ZIP round-trip tests.
Future<Uint8List> encodeFullBackupZip({
  required AppBackupData backup,
  required Future<Uint8List?> Function(String path) readAsset,
}) async {
  final archive = Archive();
  await writeFullBackupArchive<Uint8List>(
    backup: backup,
    readReferenceAsset: readAsset,
    readDesktopPetAsset: readAsset,
    assetSize: (bytes) async => bytes.length,
    writeManifest: (path, source) async {
      final bytes = utf8.encode(source);
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    },
    writeAsset: (path, bytes) async {
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    },
  );
  return Uint8List.fromList(ZipEncoder().encode(archive));
}
