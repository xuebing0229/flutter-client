import 'dart:async';

import 'package:flutter_app/core/account/account_join_connection.dart';
import 'package:flutter_app/core/account/account_transfer_protocol.dart';
import 'package:flutter_app/core/portability/app_backup_data.dart';
import 'package:flutter_test/flutter_test.dart';

class _Session implements AccountTransferClientSession {
  final result = Completer<String>();
  bool receiving = false;
  bool closed = false;

  @override
  final response = const AccountTransferResponseCode(
    folderId: 'artist-workbench-bootstrap-12345678901234567890123456789012',
    sourceDeviceId: 'source-device-123456789012',
    receiverDeviceId: 'relay-device-123456789012',
    receiverAppDeviceId: 'relay-device-123456789012',
    receiverPlatform: 'android',
    receiverName: 'new device',
    proof: 'test-proof',
  );

  @override
  Future<String> receive({
    Duration timeout = const Duration(minutes: 5),
    void Function(AccountTransferStatus status)? onStatus,
  }) {
    receiving = true;
    return result.future;
  }

  @override
  Future<String> captureDiagnosticReport() async => 'test session';

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    if (receiving && !result.isCompleted) {
      result.completeError(const FormatException('设备加入已取消。'));
    }
  }
}

String _package() => AppBackupData(
  exportedAt: DateTime.utc(2026),
  orders: const [], products: const [], nodePresets: const [],
  settings: const {'bootstrapOnly': true},
).encode();

void main() {
  test('detaching a page listener does not close the active join', () async {
    final connection = AccountJoinConnection();
    addTearDown(connection.dispose);
    final session = _Session();
    void pageListener() {}
    connection.addListener(pageListener);
    final joining = connection.start((_) async => session);
    await Future<void>.delayed(Duration.zero);
    final response = connection.response;
    expect(response, isNotNull);
    connection.removeListener(pageListener);
    expect(session.closed, isFalse);
    expect(connection.active, isTrue);
    connection.addListener(pageListener);
    expect(connection.response, response);
    session.result.complete(_package());
    await joining;
    expect(session.closed, isTrue);
    expect(connection.active, isFalse);
    expect(connection.received?.settings['joinDeviceId'],
        session.response.receiverAppDeviceId);
    expect(connection.received?.settings.containsKey('joinTransportId'), isFalse);
    expect(connection.beginCommit(), isTrue);
    connection.finishCommit(success: true);
    expect(connection.received, isNull);
    connection.removeListener(pageListener);
  });

  test('stop during startup closes a late session before accepting a new one', () async {
    final connection = AccountJoinConnection();
    addTearDown(connection.dispose);
    final pending = Completer<AccountTransferClientSession>();
    final joining = connection.start((_) => pending.future);
    final stopping = connection.stop();
    expect(connection.stopping, isTrue);
    final unused = _Session();
    await connection.start((_) async => unused);
    expect(unused.receiving, isFalse);
    final late = _Session();
    pending.complete(late);
    await stopping;
    await joining;
    expect(late.closed, isTrue);
    expect(late.receiving, isFalse);
    expect(connection.response, isNull);
    expect(connection.busy, isFalse);
  });

  test('manual stop clears a live response and ignores cancellation errors', () async {
    final connection = AccountJoinConnection();
    addTearDown(connection.dispose);
    final session = _Session();
    final joining = connection.start((_) async => session);
    await Future<void>.delayed(Duration.zero);
    expect(connection.active, isTrue);
    await connection.stop();
    await joining;
    expect(session.closed, isTrue);
    expect(connection.response, isNull);
    expect(connection.received, isNull);
    expect(connection.error, isNull);
    expect(connection.busy, isFalse);
  });
}
