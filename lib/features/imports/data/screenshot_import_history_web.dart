import 'dart:convert';

import '../../../core/web/web_platform_bridge.dart';

import 'web_screenshot_files.dart';
import 'screenshot_import_history_common.dart';

class ScreenshotImportHistory {
  const ScreenshotImportHistory();

  String _key(String accountId) =>
      'adventurers-guild.web.ocr-history.v1.$accountId';

  String _priceKey(String accountId) =>
      'adventurers-guild.web.ocr-price-memory.v1.$accountId';

  Future<String> hashImage(String token) async {
    return hashScreenshotBytes(WebScreenshotFiles.bytes(token));
  }

  Future<Set<String>> read({required String accountId}) async {
    return decodeScreenshotImportHistory(webStorageGet(_key(accountId)));
  }

  Future<void> replaceAll({
    required String accountId,
    required Iterable<String> fingerprints,
  }) async {
    final values = mergeScreenshotImportFingerprints(const [], fingerprints)
        .toList()..sort();
    webStorageSet(_key(accountId), jsonEncode(values));
  }

  Future<void> markImported({
    required String accountId,
    required Iterable<String> fingerprints,
  }) async {
    final current = await read(accountId: accountId);
    await replaceAll(
      accountId: accountId,
      fingerprints: mergeScreenshotImportFingerprints(current, fingerprints),
    );
  }

  ScreenshotPriceMemory _readPriceMemory(String accountId) {
    final memory = ScreenshotPriceMemory();
    final source = webStorageGet(_priceKey(accountId));
    if (source == null || source.trim().isEmpty) return memory;
    final raw = jsonDecode(source);
    if (raw is List) {
      for (final record in raw) {
        memory.addRecord(record);
      }
    } else {
      // Legacy browser maps had no revision. They must not beat a dated edit.
      for (final entry in decodeScreenshotPriceMap(raw).entries) {
        memory.addRecord({'key': entry.key, 'price': entry.value, 'updatedAt': 0});
      }
    }
    return memory;
  }

  Future<Map<String, double>> readPriceMemory({required String accountId}) async =>
      _readPriceMemory(accountId).prices;

  Future<List<Map<String, dynamic>>> readPriceRecords({required String accountId}) async =>
      _readPriceMemory(accountId).records;

  Future<void> replacePriceRecords({
    required String accountId, required Iterable<Map<String, dynamic>> records,
  }) async {
    final memory = ScreenshotPriceMemory();
    for (final record in records) {
      memory.addRecord(record);
    }
    webStorageSet(_priceKey(accountId), jsonEncode(memory.records));
  }

  Future<void> mergePriceRecords({
    required String accountId, required Iterable<Map<String, dynamic>> records,
  }) async {
    final memory = _readPriceMemory(accountId);
    final before = jsonEncode(memory.records);
    for (final record in records) {
      memory.addRecord(record);
    }
    final after = jsonEncode(memory.records);
    if (before != after) webStorageSet(_priceKey(accountId), after);
  }

  Future<void> rememberPrices({
    required String accountId, required Map<String, double> prices,
  }) async {
    final updatedAt = DateTime.now().microsecondsSinceEpoch;
    await mergePriceRecords(accountId: accountId, records: [
      for (final entry in validScreenshotPrices(prices).entries)
        {'key': entry.key, 'price': entry.value, 'updatedAt': updatedAt},
    ]);
  }
}
