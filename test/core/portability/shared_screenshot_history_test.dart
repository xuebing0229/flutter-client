import 'package:flutter_app/features/imports/data/screenshot_import_history_common.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('native marker files and browser maps use one price validator', () {
    final memory = ScreenshotPriceMemory();
    memory.addRecord({'key': ' title ', 'price': 80, 'updatedAt': 2});
    memory.addRecord({'key': 'title', 'price': 20, 'updatedAt': 1});
    memory.addRecord({'key': 'title', 'price': -1, 'updatedAt': 3});
    memory.addRecord({'key': 'other', 'price': double.infinity, 'updatedAt': 3});
    expect(memory.prices, {'title': 80.0});
    expect(decodeScreenshotPriceMap({' title ': 80, 'bad': -1, '': 4}),
        memory.prices);
    expect(validScreenshotPrices({' title ': 80, 'bad': -1}), memory.prices);
  });

  test('legacy history decoding deduplicates without losing valid fingerprints', () {
    expect(decodeScreenshotImportHistory('["a","a","b","",42]'), {'a', 'b'});
    expect(decodeScreenshotImportHistory('invalid'), isEmpty);
  });
}
