import 'dart:convert';

import 'package:cryptography/cryptography.dart';

String screenshotCardFingerprint({
  required String imageSha256,
  required int cardIndex,
  required bool products,
}) =>
    '${products ? 'products' : 'orders'}|$imageSha256|$cardIndex';

Future<String> hashScreenshotBytes(List<int> bytes) async {
  final hash = await Sha256().hash(bytes);
  return hash.bytes
      .map((value) => value.toRadixString(16).padLeft(2, '0'))
      .join();
}

Set<String> mergeScreenshotImportFingerprints(
  Iterable<String> current,
  Iterable<String> incoming,
) {
  return <String>{
    ...current.where((item) => item.isNotEmpty),
    ...incoming.where((item) => item.isNotEmpty),
  };
}


/// Native price rules, reused for timestamped marker files and legacy maps.
({String key, double price})? decodeScreenshotPrice(Object? rawKey, Object? rawPrice) {
  if (rawKey is! String || rawPrice is! num) return null;
  final key = rawKey.trim();
  final price = rawPrice.toDouble();
  if (key.isEmpty || !price.isFinite || price < 0) return null;
  return (key: key, price: price);
}

Map<String, double> decodeScreenshotPriceMap(Object? raw) {
  final values = <String, double>{};
  if (raw is! Map) return values;
  for (final entry in raw.entries) {
    final price = decodeScreenshotPrice(entry.key, entry.value);
    if (price != null) values[price.key] = price.price;
  }
  return values;
}

Map<String, double> validScreenshotPrices(Map<String, double> prices) =>
    decodeScreenshotPriceMap(prices);

class ScreenshotPriceMemory {
  final _values = <String, ({double price, int updatedAt})>{};

  void addRecord(Object? raw) {
    if (raw is! Map || raw['updatedAt'] is! int) return;
    final decoded = decodeScreenshotPrice(raw['key'], raw['price']);
    if (decoded == null) return;
    final updatedAt = raw['updatedAt'] as int;
    final previous = _values[decoded.key];
    if (previous == null || updatedAt > previous.updatedAt ||
        (updatedAt == previous.updatedAt && decoded.price > previous.price)) {
      _values[decoded.key] = (price: decoded.price, updatedAt: updatedAt);
    }
  }

  List<Map<String, dynamic>> get records => [
    for (final key in _values.keys.toList()..sort())
      {'key': key, 'price': _values[key]!.price, 'updatedAt': _values[key]!.updatedAt},
  ];

  Map<String, double> get prices => {
    for (final entry in _values.entries) entry.key: entry.value.price,
  };
}

Set<String> decodeScreenshotImportHistory(String? source) {
  if (source == null || source.trim().isEmpty) return <String>{};
  try {
    final raw = jsonDecode(source);
    if (raw is! List) return <String>{};
    return mergeScreenshotImportFingerprints(const [], raw.whereType<String>());
  } catch (_) {
    return <String>{};
  }
}
