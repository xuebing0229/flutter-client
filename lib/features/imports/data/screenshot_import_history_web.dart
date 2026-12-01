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

  Future<Map<String, double>> readPriceMemory({
    required String accountId,
  }) async {
    final source = webStorageGet(_priceKey(accountId));
    if (source == null || source.trim().isEmpty) return <String, double>{};
    try {
      return decodeScreenshotPriceMap(jsonDecode(source));
    } catch (_) {
      return <String, double>{};
    }
  }

  Future<void> rememberPrices({
    required String accountId,
    required Map<String, double> prices,
  }) async {
    final valid = validScreenshotPrices(prices);
    if (valid.isEmpty) return;
    final current = await readPriceMemory(accountId: accountId);
    current.addAll(valid);
    webStorageSet(_priceKey(accountId), jsonEncode(current));
  }
}
