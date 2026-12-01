import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_selector/file_selector.dart';

import 'app_backup_data.dart';
import 'backup_asset_rules.dart';
import 'backup_archive_validation.dart';

class WebImportedBackup {
  const WebImportedBackup({
    required this.backup,
    required this.includesAssets,
    required this.assets,
  });

  final AppBackupData backup;
  final bool includesAssets;
  final Map<String, Uint8List> assets;
}

class WebBackupReader {
  const WebBackupReader();

  Future<WebImportedBackup?> pickAndRead() async {
    const typeGroup = XTypeGroup(
      label: '冒险者公会备份',
      extensions: <String>['zip', 'json'],
    );
    final picked = await openFile(
      acceptedTypeGroups: const <XTypeGroup>[typeGroup],
    );
    if (picked == null) return null;
    return read(picked);
  }

  Future<WebImportedBackup> read(XFile picked) async {
    final lowerName = picked.name.toLowerCase();
    if (lowerName.endsWith('.json')) {
      return WebImportedBackup(
        backup: AppBackupData.decode(await picked.readAsString()),
        includesAssets: false,
        assets: const <String, Uint8List>{},
      );
    }
    if (!lowerName.endsWith('.zip')) {
      throw const FormatException('请选择 .zip 完整备份或 .json 旧版备份。');
    }

    final bytes = await picked.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    final indexed = indexBackupArchive(archive);
    final files = indexed.files;
    final backup = AppBackupData.decode(
      utf8.decode(_archiveFileBytes(indexed.manifest)),
    );
    await validateBackupReferencedAssets(
      backup: backup,
      archivedAssetPaths: indexed.referencePaths,
      assetSize: (path) async {
        final file = files[path];
        return file == null ? null : _archiveFileBytes(file).length;
      },
    );
    final assets = <String, Uint8List>{};
    final referenceImages = [
      for (final order in backup.orders) ...order.referenceImages,
      for (final product in backup.products) ...product.referenceImages,
    ];
    for (final image in referenceImages) {
      final file = files[image.relativePath];
      assets[image.relativePath] = _archiveFileBytes(file!);
    }

    final desktopPetPaths =
        BackupAssetRules.desktopPetAssetPaths(backup.settings['desktopPetBackup'], strict: true);
    for (final path in desktopPetPaths) {
      final file = files[path];
      if (file == null) {
        throw FormatException('桌宠备份缺少素材：$path');
      }
      assets[path] = _archiveFileBytes(file);
    }

    return WebImportedBackup(
      backup: backup,
      includesAssets: true,
      assets: assets,
    );
  }

  Uint8List _archiveFileBytes(ArchiveFile file) => file.content;

}
