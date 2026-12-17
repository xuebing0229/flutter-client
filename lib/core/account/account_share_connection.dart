import 'dart:async';

import 'package:flutter/foundation.dart';

import '../sync/sync_coordinator.dart';
import '../user_error_message.dart';
import 'account_transfer_service.dart';

/// Lives with the signed-in workspace, not the add-device route.
class AccountShareConnection extends ChangeNotifier {
  AccountShareConnection({
    required this.coordinator,
    required this.buildTransferPackage,
  }) {
    coordinator.addListener(_accountChanged);
  }

  final SyncCoordinator coordinator;
  final Future<String> Function() buildTransferPackage;
  SyncthingAccountTransferServer? server;
  Timer? _timer;
  DateTime? _deadline;
  DateTime? _ackUntil;
  Future<void>? _startTask;
  Future<void>? _pollTask;
  Future<void>? _acceptTask;
  Future<void>? _stopTask;
  int _generation = 0;
  bool _disposed = false;
  bool starting = false;
  bool stopping = false;
  bool responseBusy = false;
  bool finalizing = false;
  bool completed = false;
  bool receiverConfirmed = false;
  String? error;
  String? diagnostics;

  bool get active => !stopping && (starting || (server != null && !completed));
  bool get keepsTransportAlive => active || stopping || (completed && server != null);
  bool get canStart => !_disposed && !active && !stopping && !finalizing;
  bool get canStop => active && !finalizing;
  bool _current(int generation) => !_disposed && generation == _generation;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _accountChanged() {
    if (!active || stopping) return;
    final state = coordinator.accountStore.syncSnapshot;
    if (coordinator.syncPaused || !coordinator.accountStore.isUnlocked ||
        state == null || state.accountId != coordinator.accountId ||
        state.isRevoked(coordinator.deviceId)) {
      unawaited(stop());
    }
  }

  Future<void> start() async {
    if (!canStart) return;
    if (server != null) await stop();
    if (!canStart) return;
    if (coordinator.syncPaused || !coordinator.accountStore.isUnlocked) {
      error = '同步已暂停或账号未登录，请恢复后再连接。';
      _changed();
      return;
    }
    final generation = ++_generation;
    starting = true;
    completed = false;
    receiverConfirmed = false;
    error = null;
    diagnostics = null;
    _changed();
    final task = _start(generation);
    _startTask = task;
    await task;
    if (identical(_startTask, task)) _startTask = null;
  }

  Future<void> _start(int generation) async {
    SyncthingAccountTransferServer? next;
    try {
      try {
        await coordinator.activateTransport();
      } catch (failure) {
        diagnostics = '原设备同步核心启动失败：$failure';
      }
      if (!_current(generation)) return;
      if (coordinator.syncPaused) throw StateError('同步已暂停。');
      final payload = await buildTransferPackage();
      if (!_current(generation)) return;
      next = await SyncthingAccountTransferServer.start(
        payload: payload, onDiagnostic: (report) {
          if (_current(generation)) diagnostics = report;
        },
      );
      if (!_current(generation)) {
        await next.close();
        return;
      }
      server = next;
      _deadline = DateTime.now().add(const Duration(minutes: 10));
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => _tick());
    } catch (failure) {
      if (_current(generation)) {
        diagnostics = '${diagnostics ?? ''}\nserver.start.error: $failure';
        error = userErrorMessage(failure, action: '启动连接失败',
          fallback: '设备连接失败，请检查网络后重试。');
      }
      await next?.close();
    } finally {
      if (_current(generation)) {
        starting = false;
        _changed();
      }
    }
  }

  Future<void> accept(String source) async {
    final current = server;
    if (!active || current == null || responseBusy || receiverConfirmed) return;
    final generation = _generation;
    responseBusy = true;
    error = null;
    _changed();
    final task = _accept(current, source, generation);
    _acceptTask = task;
    await task;
    if (identical(_acceptTask, task)) _acceptTask = null;
  }

  Future<void> _accept(SyncthingAccountTransferServer current, String source,
      int generation) async {
    try {
      if (coordinator.syncPaused) throw StateError('同步已暂停。');
      await current.acceptResponse(AccountTransferResponseCode.decode(source));
      if (_current(generation)) receiverConfirmed = true;
    } catch (failure) {
      if (_current(generation)) {
        error = userErrorMessage(failure, action: '确认新设备失败');
      }
    } finally {
      if (_current(generation)) {
        responseBusy = false;
        _changed();
      }
    }
  }

  void _tick() {
    final current = server;
    if (_disposed || stopping || current == null) return;
    final now = DateTime.now();
    if (completed) {
      if (_ackUntil != null && !now.isBefore(_ackUntil!)) {
        _timer?.cancel();
        _timer = null;
        server = null;
        unawaited(current.close());
        _changed();
      }
      return;
    }
    if (!finalizing && _deadline != null && !now.isBefore(_deadline!)) {
      unawaited(stop(timedOut: true));
      return;
    }
    if (_pollTask != null || responseBusy) return;
    final task = _poll(current, _generation);
    _pollTask = task;
    unawaited(task.whenComplete(() {
      if (identical(_pollTask, task)) _pollTask = null;
    }));
  }

  Future<void> _poll(SyncthingAccountTransferServer current, int generation) async {
    try {
      await current.poll();
      if (!_current(generation)) return;
      if (current.receiverFinished && !current.transferred) {
        finalizing = true;
        _changed();
        await _finalize(current);
      }
      if (!_current(generation)) return;
      if (current.transferred) {
        completed = true;
        error = null;
        _ackUntil = DateTime.now().add(const Duration(minutes: 2));
      }
    } catch (failure) {
      if (_current(generation)) {
        error = userErrorMessage(failure, action: '完成设备加入失败');
      }
    } finally {
      if (_current(generation)) {
        finalizing = false;
        _changed();
      }
    }
  }

  Future<void> _finalize(SyncthingAccountTransferServer current) async {
    final deviceId = current.acceptedReceiverDeviceId;
    final name = current.acceptedReceiverName;
    if (deviceId == null || name == null) throw StateError('新设备身份尚未确认。');
    final platform = current.acceptedReceiverPlatform?.trim();
    final appId = current.acceptedReceiverAppDeviceId?.trim();
    var relay = platform == 'web' || isAccountTransferRelayIdentity(deviceId) ||
        current.relayFallbackActive;
    if (!relay) {
      try {
        await coordinator.bootstrapPeerTransport(
          deviceId: deviceId, name: name, appDeviceId: appId, platform: platform,
        );
      } catch (failure) {
        if (appId == null || platform == null) rethrow;
        current.recordNativeFinalizationFailure(failure);
        relay = true;
      }
    }
    if (relay) {
      if (appId == null || appId.length < 16 || platform == null) {
        throw StateError('新设备身份尚未确认。');
      }
      await coordinator.bootstrapRelayPeer(
        appDeviceId: appId, name: name, platform: platform,
      );
    }
    await current.completeTransfer();
  }

  Future<String> captureDiagnosticReport() async {
    final current = server;
    var report = '';
    if (current != null) {
      try {
        report = await current.captureDiagnosticReport().timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
    return '${diagnostics ?? ''}\n$report';
  }

  Future<void> stop({bool timedOut = false}) {
    if (_stopTask != null) return _stopTask!;
    final task = _stop(timedOut);
    _stopTask = task;
    return task.whenComplete(() {
      if (identical(_stopTask, task)) _stopTask = null;
    });
  }

  Future<void> _stop(bool timedOut) async {
    stopping = true;
    _changed();
    // Let an already-started account commit finish before closing its channel.
    if (finalizing) await _pollTask;
    ++_generation;
    _timer?.cancel();
    _timer = null;
    final current = server;
    server = null;
    try {
      await current?.close();
      await _startTask;
      await _acceptTask;
      await _pollTask;
    } finally {
      starting = false;
      stopping = false;
      responseBusy = false;
      finalizing = false;
      completed = false;
      receiverConfirmed = false;
      error = timedOut ? '本次连接已超时，请重新开始连接。' : null;
      _changed();
    }
  }

  @override
  void dispose() {
    coordinator.removeListener(_accountChanged);
    _disposed = true;
    unawaited(stop());
    super.dispose();
  }
}
