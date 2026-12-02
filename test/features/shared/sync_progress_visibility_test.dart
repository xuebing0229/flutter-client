import 'package:flutter_app/features/sync/presentation/sync_page_common.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sync progress presentation preserves peer and handshake state', () {
    final progress = readSyncProgress({
      'completion': 99.96,
      'deviceName': '  电脑  ',
      'direction': 'sending',
      'remoteState': 'paused',
    });
    expect(progress.percent, '100%');
    expect(progress.peerLabel, '「电脑」');
    expect(progress.direction, 'sending');
    expect(progress.repairingHandshake, isTrue);
    final empty = readSyncProgress({});
    expect(empty.completion, 0);
    expect(empty.peerLabel, '另一台设备');
    expect(empty.repairingHandshake, isFalse);
  });

  test('sync visibility requires data and unfinished work', () {
    expect(hasVisibleSyncProgress(null), isFalse);
    expect(hasVisibleSyncProgress({'completion': 10}), isFalse);
    expect(hasVisibleSyncProgress({'globalBytes': 100, 'completion': 100}), isFalse);
    expect(hasVisibleSyncProgress({'globalBytes': 100, 'completion': 50}), isTrue);
    expect(hasVisibleSyncProgress({'globalItems': 1, 'needItems': 1}), isTrue);
    expect(hasVisibleSyncProgress({'globalBytes': 100, 'needBytes': 1, 'completion': 100}), isTrue);
  });
}
