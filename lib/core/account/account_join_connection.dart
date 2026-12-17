import 'dart:async';

import 'package:flutter/foundation.dart';

import '../portability/app_backup_data.dart';
import '../user_error_message.dart';
import 'account_transfer_protocol.dart';

/// One receiver session per account store, independent of navigation routes.
/// The account package stays in memory until the user confirms adoption.
class AccountJoinConnection extends ChangeNotifier {
  AccountTransferClientSession? _session;
  Future<void>? _task;
  int _generation = 0;
  bool _disposed = false;
  bool starting = false;
  bool stopping = false;
  bool committing = false;
  AppBackupData? received;
  AccountTransferStatus? status;
  String? error;
  String? diagnostics;

  bool get active => !stopping && (starting || _session != null);
  bool get busy => active || stopping || committing;
  String? get response => _session?.response.encode();

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> start(
    Future<AccountTransferClientSession> Function(void Function(String)) create,
  ) async {
    if (_disposed || busy || received != null) return;
    final generation = ++_generation;
    starting = true;
    error = null;
    status = null;
    diagnostics = null;
    _changed();
    final task = _run(generation, create);
    _task = task;
    await task;
    if (identical(_task, task)) _task = null;
  }

  bool _current(int generation) => !_disposed && generation == _generation;

  Future<void> _run(
    int generation,
    Future<AccountTransferClientSession> Function(void Function(String)) create,
  ) async {
    AccountTransferClientSession? session;
    try {
      session = await create((report) {
        if (_current(generation)) diagnostics = report;
      });
      if (!_current(generation)) return;
      _session = session;
      starting = false;
      _changed();
      final source = await session.receive(onStatus: (value) {
        if (!_current(generation)) return;
        status = value;
        _changed();
      });
      if (!_current(generation)) return;
      final backup = AppBackupData.decode(source);
      final id = session.response.receiverAppDeviceId?.trim();
      received = AppBackupData(
        exportedAt: backup.exportedAt, orders: backup.orders,
        products: backup.products, nodePresets: backup.nodePresets,
        focusSessions: backup.focusSessions,
        accountSyncState: backup.accountSyncState, syncRecords: backup.syncRecords,
        settings: {
          ...backup.settings,
          if (id != null && id.length >= 16) 'joinDeviceId': id,
          if (!session.response.relayOnly)
            'joinTransportId': session.response.receiverDeviceId,
        },
      );
    } catch (failure) {
      if (_current(generation)) {
        diagnostics = '${diagnostics ?? '冒险者公会设备加入诊断'}\nclient.error: $failure';
        error = userErrorMessage(failure, action: '设备确认失败',
          fallback: '设备连接失败，请检查网络后重新连接。');
      }
    } finally {
      if (session != null) {
        if (_current(generation) && error != null) {
          try {
            diagnostics = '${diagnostics ?? ''}\n${await session.captureDiagnosticReport().timeout(const Duration(seconds: 3))}';
          } catch (_) {}
        }
        try {
          await session.close();
        } catch (_) {}
      }
      if (_current(generation)) {
        _session = null;
        starting = false;
        _changed();
      }
    }
  }

  Future<String> captureDiagnosticReport() async {
    final session = _session;
    String report = '';
    if (session != null) {
      try {
        report = await session.captureDiagnosticReport().timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
    return '${diagnostics ?? ''}\n$report';
  }

  bool beginCommit() {
    if (_disposed || busy || received == null) return false;
    committing = true;
    _changed();
    return true;
  }

  void finishCommit({required bool success}) {
    if (success) received = null;
    committing = false;
    _changed();
  }

  Future<void> stop() async {
    if (stopping || committing || (!active && received == null)) return;
    ++_generation;
    stopping = true;
    starting = false;
    final session = _session;
    _session = null;
    received = null;
    status = null;
    error = null;
    _changed();
    try {
      try {
        await session?.close();
      } catch (_) {}
      await _task;
    } finally {
      stopping = false;
      _changed();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(stop());
    super.dispose();
  }
}
