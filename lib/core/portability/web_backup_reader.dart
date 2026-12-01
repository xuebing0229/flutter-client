import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_selector/file_selector.dart';

import 'app_backup_data.dart';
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
    if (isLegacyJsonBackup(picked.name)) {
      return WebImportedBackup(
        backup: AppBackupData.decode(await picked.readAsString()),
        includesAssets: false,
        assets: const <String, Uint8List>{},
      );
    }
    final bytes = await picked.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes, verify: true);
    final indexed = indexBackupArchive(archive);
    final files = indexed.files;
    final validated = await readValidatedBackupArchive(
      index: indexed,
      readManifest: () async => utf8.decode(_archiveFileBytes(indexed.manifest)),
      assetSize: (path) async {
        final file = files[path];
        return file == null ? null : _archiveFileBytes(file).length;
      },
    );
    final assets = <String, Uint8List>{
      for (final path in validated.assetPaths)
        path: _archiveFileBytes(files[path]!),
    };

    return WebImportedBackup(
      backup: validated.backup,
      includesAssets: true,
      assets: assets,
    );
  }

  Uint8List _archiveFileBytes(ArchiveFile file) => file.content;

}
