import 'dart:io';
import 'dart:convert';

import 'package:archive/archive_io.dart';

import '../sync/sync_record_store.dart';
import '../desktop_pet/desktop_pet_service_native.dart';
import '../../features/imports/data/screenshot_import_history_native.dart';
import 'full_backup_logic.dart';
import 'app_backup_data.dart';
import 'backup_asset_rules.dart';
import 'backup_archive_validation.dart';
import 'data_portability_file_bridge.dart';

class ImportedBackupBundle {
  ImportedBackupBundle({
    required this.backup,
    required this.includesBundledAssets,
    this.extractedDirectory,
  });

  final AppBackupData backup;
  final bool includesBundledAssets;
  final Directory? extractedDirectory;

  Directory? get assetDirectory {
    final root = extractedDirectory;
    if (root == null) return null;
    return Directory(
      '${root.path}${Platform.pathSeparator}assets',
    );
  }

  /// Shared staging for account entry and the logged-in restore.
  Future<void> stageAuxiliary({
    required String accountId, required Directory stagingRoot,
    Map<String, String> migratedReceiptImages = const {},
  }) async {
    const historyStore = ScreenshotImportHistory();
    final history = parseScreenshotImportHistory(backup);
    final prices = parseScreenshotPriceMemory(backup);
    final pet = backup.settings['desktopPetBackup'];
    for (final entry in migratedReceiptImages.entries) {
      if (!BackupAssetRules.isReceiptBackgroundAssetPath(entry.key)) {
        throw const FormatException('小票背景素材路径无效。');
      }
      final file = File([stagingRoot.path, ...entry.key.split('/')].join(Platform.pathSeparator));
      if (await file.exists()) continue;
      await file.parent.create(recursive: true);
      await file.writeAsBytes(base64Decode(entry.value), flush: true);
    }
    if (history != null) {
      await historyStore.stageReplacement(accountId: accountId,
        fingerprints: history, stagingRoot: stagingRoot);
    }
    if (prices != null) {
      await historyStore.stagePriceReplacement(stagingRoot: stagingRoot, records: prices);
    }
    if (pet != null) {
      final root = extractedDirectory;
      if (root == null) throw const FormatException('桌宠备份缺少随包美术文件。');
      await DesktopPetAccountSync.stageFullBackup(
        rawManifest: pet, extractedRoot: root, stagingRoot: stagingRoot,
      );
    }
  }

  Future<void> finishAuxiliaryRestore(String accountId) async {
    if (parseScreenshotImportHistory(backup) != null) {
      await const ScreenshotImportHistory().finishStagedReplacement(accountId);
    }
  }

  Future<void> dispose() async {
    final root = extractedDirectory;
    if (root == null) return;
    try {
      if (await root.exists()) {
        await root.delete(recursive: true);
      }
    } catch (_) {
      // Temporary import files can be cleaned by the OS if a handle lingers.
    }
  }
}

class FullBackupBundleService {
  FullBackupBundleService({
    SyncRecordStore? syncRecordStore,
    DataPortabilityFileBridge fileBridge =
        const DataPortabilityFileBridge(),
  }) : _syncRecordStore = syncRecordStore ?? SyncRecordStore(),
       _fileBridge = fileBridge;

  static const String manifestFileName = BackupAssetRules.manifestFileName;

  final SyncRecordStore _syncRecordStore;
  final DataPortabilityFileBridge _fileBridge;

  Future<bool> exportFullBackup({
    required String accountId,
    required AppBackupData backup,
    required String fileName,
    Map<String, File> bundledLocalFiles = const <String, File>{},
  }) async {
    final syncRoot = await _syncRecordStore.rootDirectory(accountId);
    final temporary = await Directory.systemTemp.createTemp(
      'adventurers-guild-backup-',
    );
    final manifest = File(
      '${temporary.path}${Platform.pathSeparator}$manifestFileName',
    );
    final archiveFile = File(
      '${temporary.path}${Platform.pathSeparator}bundle.zip',
    );

    try {
      final encoder = ZipFileEncoder();
      encoder.create(archiveFile.path);
      try {
        await writeFullBackupArchive<File>(
          backup: backup,
          readReferenceAsset: (path) async {
            final file = File(_joinRelative(syncRoot.path, path));
            return await file.exists() ? file : null;
          },
          readDesktopPetAsset: (path) async {
            final file = bundledLocalFiles[path];
            return file != null && await file.exists() ? file : null;
          },
          assetSize: (file) => file.length(),
          additionalDesktopPetPaths: bundledLocalFiles.keys,
          writeManifest: (path, source) async {
            await manifest.writeAsString(source, flush: true);
            await encoder.addFile(manifest, path);
          },
          writeAsset: (path, file) async {
            // Keep streaming already-compressed images from disk.
            await encoder.addFile(file, path, ZipFileEncoder.store);
          },
        );
      } finally {
        await encoder.close();
      }

      return await _fileBridge.exportLocalFile(
        sourcePath: archiveFile.path,
        fileName: fileName,
        mimeType: 'application/zip',
      );
    } finally {
      try {
        if (await temporary.exists()) {
          await temporary.delete(recursive: true);
        }
      } catch (_) {}
    }
  }

  Future<ImportedBackupBundle?> pickAndReadBackup() async {
    final picked = await _fileBridge.pickBackupFile();
    if (picked == null) return null;

    final source = File(picked.path);
    try {
      return await readBackupFile(
        source,
        displayName: picked.name,
      );
    } finally {
      if (picked.temporary) {
        try {
          if (await source.exists()) await source.delete();
        } catch (_) {
          // Android picker copies live in app cache and can be reclaimed by the
          // OS if a provider/file handle briefly prevents immediate cleanup.
        }
      }
    }
  }

  Future<ImportedBackupBundle> readBackupFile(
    File file, {
    String? displayName,
  }) async {
    if (!await file.exists()) {
      throw const FormatException('备份文件已经不可用，请重新选择。');
    }

    if (isLegacyJsonBackup(displayName ?? file.path)) {
      return ImportedBackupBundle(
        backup: AppBackupData.decode(await file.readAsString()),
        includesBundledAssets: false,
      );
    }

    final temporary = await Directory.systemTemp.createTemp(
      'adventurers-guild-restore-',
    );
    InputFileStream? input;
    Archive? archive;

    try {
      input = InputFileStream(file.path);
      archive = ZipDecoder().decodeStream(input);

      final indexed = indexBackupArchive(archive);

      await extractArchiveToDisk(archive, temporary.path);

      final manifest = File(
        '${temporary.path}${Platform.pathSeparator}$manifestFileName',
      );
      if (!await manifest.exists()) {
        throw const FormatException('完整备份的数据清单无法读取。');
      }

      final validated = await readValidatedBackupArchive(
        index: indexed,
        readManifest: manifest.readAsString,
        assetSize: (path) async {
          final file = File(_joinRelative(temporary.path, path));
          return await file.exists() ? await file.length() : null;
        },
      );

      await input.close();
      input = null;
      await archive.clear();
      archive = null;

      return ImportedBackupBundle(
        backup: validated.backup,
        includesBundledAssets: true,
        extractedDirectory: temporary,
      );
    } catch (_) {
      try {
        if (input != null) await input.close();
      } catch (_) {}
      try {
        if (archive != null) await archive.clear();
      } catch (_) {}
      try {
        if (await temporary.exists()) {
          await temporary.delete(recursive: true);
        }
      } catch (_) {}
      rethrow;
    }
  }

  static String _joinRelative(String root, String relativePath) {
    return <String>[
      root,
      ...relativePath.split('/'),
    ].join(Platform.pathSeparator);
  }
}
