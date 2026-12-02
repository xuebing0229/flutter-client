import 'package:flutter_app/features/sync/presentation/sync_page_common.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sync visibility requires data and unfinished work', () {
    expect(hasVisibleSyncProgress(null), isFalse);
    expect(hasVisibleSyncProgress({'completion': 10}), isFalse);
    expect(hasVisibleSyncProgress({'globalBytes': 100, 'completion': 100}), isFalse);
    expect(hasVisibleSyncProgress({'globalBytes': 100, 'completion': 50}), isTrue);
    expect(hasVisibleSyncProgress({'globalItems': 1, 'needItems': 1}), isTrue);
    expect(hasVisibleSyncProgress({'globalBytes': 100, 'needBytes': 1, 'completion': 100}), isTrue);
  });
}
