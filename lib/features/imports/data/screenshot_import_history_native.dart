import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../../core/account/account_models.dart';
import '../../../core/storage/atomic_file.dart';
import '../../../core/sync/embedded_syncthing_bridge.dart';
import '../../../core/sync/sync_record_store.dart';
import 'screenshot_import_history_common.dart';

class ScreenshotImportHistory {
  const ScreenshotImportHistory({
    SyncRecordStore? syncRecordStore,
    this.syncBridge = const EmbeddedSyncthingBridge(),
  }) : _syncRecordStore = syncRecordStore;

  final SyncRecordStore? _syncRecordStore;
  final EmbeddedSyncthingBridge syncBridge;

  SyncRecordStore get _store => _syncRecordStore ?? SyncRecordStore();

  Future<File> _legacyFile(String accountId) async {
    final dir = await getApplicationSupportDirectory();
    final safeId = requireValidAccountId(accountId);
    return File(
      '${dir.path}/accounts/$safeId/screenshot-import-history-v1.json',
    );
  }

  Directory _syncDirectoryAt(Directory root) => Directory(
    '${root.path}${Platform.pathSeparator}auxiliary'
    '${Platform.pathSeparator}screenshot-import-history-v2',
  );

  Future<Directory> _syncDirectory(String accountId) async =>
      _syncDirectoryAt(await _store.rootDirectory(accountId));

  Directory _priceMemoryDirectoryAt(Directory root) => Directory(
    '${root.path}${Platform.pathSeparator}auxiliary'
    '${Platform.pathSeparator}screenshot-import-price-memory-v1',
  );

  Future<Directory> _priceMemoryDirectory(String accountId) async =>
      _priceMemoryDirectoryAt(await _store.rootDirectory(accountId));

  String _markerName(String fingerprint) =>
      base64Url.encode(utf8.encode(fingerprint)).replaceAll('=', '');

  Future<void> _writeMarkers({
    required String accountId,
    required Iterable<String> fingerprints,
    Directory? targetDirectory,
    bool requestScan = true,
  }) async {
    final values = mergeScreenshotImportFingerprints(const [], fingerprints);
    if (values.isEmpty) return;
    final directory = targetDirectory ?? await _syncDirectory(accountId);
    await directory.create(recursive: true);
    var wrote = false;
    for (final fingerprint in values) {
      final file = File(
        '${directory.path}${Platform.pathSeparator}'
        '${_markerName(fingerprint)}.json',
      );
      if (await file.exists()) continue;
      await atomicWriteString(
        file,
        jsonEncode(<String, dynamic>{'fingerprint': fingerprint}),
      );
      wrote = true;
    }
    if (wrote && requestScan) {
      try {
        await syncBridge.requestScan(accountId: accountId);
      } catch (_) {
        // Marker files remain in the shared folder for the next normal scan.
      }
    }
  }

  Future<Set<String>> _readSynced(String accountId) async {
    final directory = await _syncDirectory(accountId);
    if (!await directory.exists()) return <String>{};
    final result = <String>{};
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        final raw = jsonDecode(await entity.readAsString());
        if (raw is Map && raw['fingerprint'] is String) {
          final fingerprint = (raw['fingerprint'] as String).trim();
          if (fingerprint.isNotEmpty) result.add(fingerprint);
        }
      } catch (_) {
        // One malformed marker must not hide the rest of the import history.
      }
    }
    return result;
  }

  Future<Set<String>> _readLegacy(String accountId) async {
    final file = await _legacyFile(accountId);
    if (!await file.exists()) return <String>{};
    try {
      return decodeScreenshotImportHistory(await file.readAsString());
    } catch (_) {
      return <String>{};
    }
  }

  Future<String> hashImage(String path) async {
    return hashScreenshotBytes(await File(path).readAsBytes());
  }

  Future<Set<String>> read({required String accountId}) async {
    final synced = await _readSynced(accountId);
    final legacy = await _readLegacy(accountId);
    if (legacy.isNotEmpty) {
      synced.addAll(legacy);
      await _writeMarkers(accountId: accountId, fingerprints: legacy);
      try {
        final file = await _legacyFile(accountId);
        if (await file.exists()) await file.delete();
      } catch (_) {
        // Migration already succeeded in the shared workspace. A stale local
        // copy is harmless and will be retried next time.
      }
    }
    return synced;
  }

  Future<void> _replaceMarkers({
    required String accountId,
    required Iterable<String> fingerprints,
    required Directory directory,
    required bool requestScan,
  }) async {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
    await _writeMarkers(
      accountId: accountId, fingerprints: fingerprints,
      targetDirectory: directory, requestScan: requestScan,
    );
  }

  Future<void> replaceAll({
    required String accountId,
    required Iterable<String> fingerprints,
  }) async {
    await _replaceMarkers(
      accountId: accountId, fingerprints: fingerprints,
      directory: await _syncDirectory(accountId), requestScan: true,
    );
    await finishStagedReplacement(accountId);
  }

  /// The same marker writer, directed into the native atomic restore staging
  /// directory. Do not notify Syncthing until the complete directory commits.
  Future<void> stageReplacement({
    required String accountId,
    required Iterable<String> fingerprints,
    required Directory stagingRoot,
  }) => _replaceMarkers(
    accountId: accountId, fingerprints: fingerprints,
    directory: _syncDirectoryAt(stagingRoot), requestScan: false,
  );

  Future<void> finishStagedReplacement(String accountId) async {
    try {
      final legacy = await _legacyFile(accountId);
      if (await legacy.exists()) await legacy.delete();
    } catch (_) {}
  }

  Future<void> markImported({
    required String accountId,
    required Iterable<String> fingerprints,
  }) async {
    await _writeMarkers(
      accountId: accountId,
      fingerprints: fingerprints,
    );
  }

  Future<ScreenshotPriceMemory> _readPriceRecords(Directory directory) async {
    final memory = ScreenshotPriceMemory();
    if (!await directory.exists()) return memory;

    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      try {
        memory.addRecord(jsonDecode(await entity.readAsString()));
      } catch (_) {
        // One damaged or conflicted entry must not hide the rest.
      }
    }
    return memory;
  }

  Future<Map<String, double>> readPriceMemory({
    required String accountId,
  }) async => (await _readPriceRecords(await _priceMemoryDirectory(accountId))).prices;

  Future<List<Map<String, dynamic>>> readPriceRecords({
    required String accountId,
  }) async => (await _readPriceRecords(await _priceMemoryDirectory(accountId))).records;

  Future<void> _writePriceRecords(
    Directory directory, Iterable<Map<String, dynamic>> records,
  ) async {
    await directory.create(recursive: true);
    for (final record in records) {
      final name = base64Url.encode(utf8.encode(record['key'] as String))
          .replaceAll('=', '');
      await atomicWriteString(
        File('${directory.path}${Platform.pathSeparator}$name.json'),
        jsonEncode(record),
      );
    }
  }

  Future<void> mergePriceRecords({
    required String accountId, required Iterable<Map<String, dynamic>> records,
  }) async {
    final directory = await _priceMemoryDirectory(accountId);
    final memory = await _readPriceRecords(directory);
    final before = {for (final record in memory.records) record['key']: jsonEncode(record)};
    for (final record in records) {
      memory.addRecord(record);
    }
    final changes = memory.records.where((record) =>
        before[record['key']] != jsonEncode(record)).toList();
    if (changes.isEmpty) return;
    await _writePriceRecords(directory, changes);
    try {
      await syncBridge.requestScan(accountId: accountId);
    } catch (_) {
      // Files are durable and discovered on the normal scan.
    }
  }

  Future<void> replacePriceRecords({
    required String accountId, required Iterable<Map<String, dynamic>> records,
  }) async {
    await stagePriceReplacement(
      stagingRoot: await _store.rootDirectory(accountId), records: records,
    );
    await syncBridge.requestScan(accountId: accountId);
  }

  Future<void> stagePriceReplacement({
    required Directory stagingRoot,
    required Iterable<Map<String, dynamic>> records,
  }) async {
    final directory = _priceMemoryDirectoryAt(stagingRoot);
    if (await directory.exists()) await directory.delete(recursive: true);
    final memory = ScreenshotPriceMemory();
    for (final record in records) {
      memory.addRecord(record);
    }
    await _writePriceRecords(directory, memory.records);
  }

  Future<void> rememberPrices({
    required String accountId,
    required Map<String, double> prices,
  }) async {
    final valid = validScreenshotPrices(prices);
    if (valid.isEmpty) return;

    final updatedAt = DateTime.now().microsecondsSinceEpoch;
    await mergePriceRecords(accountId: accountId, records: [
      for (final entry in valid.entries)
        {'key': entry.key, 'price': entry.value, 'updatedAt': updatedAt},
    ]);
  }
}
