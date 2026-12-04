import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/features/sync/presentation/sync_page_common.dart';

void main() {
  test('missing file version is explained in Chinese', () {
    final message = syncErrorMessage(
      '同步目录错误：syncing: no connected device has the required version of this file',
    );
    expect(message, contains('暂无在线设备持有所需的数据版本'));
    expect(message, isNot(contains('syncing:')));
  });

  test('missing native file reports its data category without exposing a path', () {
    final message = syncErrorMessage(
      '同步目录错误：account-states/abc.json: syncing: no connected device has the required version of this file',
    );
    expect(message, contains('未同步内容：账号信息'));
    expect(message, isNot(contains('abc.json')));
  });

  test('known network and storage errors are localized', () {
    expect(syncErrorMessage('SocketException: Connection refused'),
        contains('检查网络'));
    expect(syncErrorMessage('no space left on device'), contains('存储空间不足'));
    expect(syncErrorMessage('permission denied'), contains('存储权限'));
  });

  test('existing Chinese diagnostics keep their useful context', () {
    expect(syncErrorMessage(StateError('当前设备记录不存在。')),
        '当前设备记录不存在。');
    expect(syncErrorMessage('发送同步数据失败：Unexpected exception detail'),
        '发送同步数据失败。请稍后重试。');
    expect(syncErrorMessage('读取同步状态失败: Unexpected exception detail'),
        '读取同步状态失败。请稍后重试。');
  });

  test('unrecognized raw errors are never shown verbatim', () {
    expect(syncErrorMessage('Unexpected internal error'),
        '同步遇到异常，请稍后重试。');
  });

  test('remaining bytes and items keep incomplete progress visible', () {
    expect(hasVisibleSyncProgress({
      'completion': 98.2,
      'globalBytes': 62900,
      'needBytes': 1120,
    }), isTrue);
    expect(hasVisibleSyncProgress({
      'completion': 100,
      'globalItems': 2,
      'needItems': 1,
    }), isTrue);
    expect(hasVisibleSyncProgress({
      'completion': 100,
      'globalBytes': 62900,
      'needBytes': 0,
      'needItems': 0,
    }), isFalse);
  });
}
