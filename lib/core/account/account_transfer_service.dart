import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../sync/embedded_syncthing_bridge.dart';
import 'account_transfer_protocol.dart';
import 'account_transfer_relay_receiver.dart';
import 'device_descriptor.dart';

export 'account_transfer_protocol.dart';

class _AccountTransferDiagnostics {
  _AccountTransferDiagnostics({required this.role});

  final String role;
  final List<String> _lines = <String>[];
  String? _lastStatusFingerprint;

  void event(String name, [Map<String, Object?> details = const <String, Object?>{}]) {
    final stamp = DateTime.now().toUtc().toIso8601String();
    final payload = details.isEmpty ? '' : ' ${jsonEncode(details)}';
    _lines.add('$stamp $name$payload');
    if (_lines.length > 500) {
      _lines.removeRange(0, _lines.length - 500);
    }
  }

  void status(
    String name,
    EmbeddedSyncthingStatus status, {
    required String folderId,
    bool force = false,
  }) {
    final data = <String, Object?>{
      'folderId': folderId,
      'platform': Platform.operatingSystem,
      'available': status.available,
      'running': status.running,
      'localDeviceId': status.deviceId,
      'version': status.version,
      'folderConfiguredDevices': status.configuredDevices,
      'folderConnectedDeviceIds': status.connectedDeviceIds,
      'allConfiguredDevices': status.allConfiguredDevices,
      'allConnectedDeviceIds': status.allConnectedDeviceIds,
      'folderState': status.folderState,
      'remoteFolderStates': status.remoteFolderStates,
      'folderErrors': status.folderErrors,
      'syncProgress': status.syncProgress,
      'error': status.error,
    };
    final fingerprint = jsonEncode(data);
    if (!force && fingerprint == _lastStatusFingerprint) return;
    _lastStatusFingerprint = fingerprint;
    event(name, data);
  }

  String report() {
    return <String>[
      '冒险者公会设备加入诊断',
      'role=$role',
      'generatedAt=${DateTime.now().toUtc().toIso8601String()}',
      ..._lines,
    ].join('\n');
  }
}

Future<String?> prepareAccountTransferNativeIdentity({
  required Future<bool> Function() prepare,
  required Future<String?> Function() readIdentity,
  required void Function(Object) onFailure,
}) async {
  try {
    if (!await prepare()) {
      throw StateError('临时同步目录尚未准备好。');
    }
    final id = (await readIdentity())?.trim();
    if (id == null || id.length < 20 || isAccountTransferRelayIdentity(id)) {
      throw const FormatException('无法读取本机同步设备身份。');
    }
    return id;
  } catch (error) {
    onFailure(error);
    return null;
  }
}

class SyncthingAccountTransferServer {
  SyncthingAccountTransferServer._({
    required this.descriptor,
    required EmbeddedSyncthingBridge bridge,
    required Directory folder,
    required File payloadFile,
    required File doneFile,
    required File ackFile,
    required String encryptedPayload,
    required _AccountTransferDiagnostics diagnostics,
    void Function()? onTransferred,
  }) : _bridge = bridge,
       _folder = folder,
       _payloadFile = payloadFile,
       _doneFile = doneFile,
       _ackFile = ackFile,
       _encryptedPayload = encryptedPayload,
       _diagnostics = diagnostics,
       _onTransferred = onTransferred;

  final EmbeddedSyncthingBridge _bridge;
  final Directory _folder;
  final File _payloadFile;
  final File _doneFile;
  final File _ackFile;
  final String _encryptedPayload;
  final _AccountTransferDiagnostics _diagnostics;
  final void Function()? _onTransferred;

  final AccountTransferDescriptor descriptor;

  AccountTransferRelaySession? _relaySession;
  String? _relayReceiverDeviceId;
  DateTime? _lastRelayPayloadPublishAt;
  AccountTransferResponseCode? _acceptedResponse;
  DateTime? _responseAcceptedAt;
  bool _relayFallbackActive = false;
  String? _relayAckBody;

  bool _closed = false;
  bool _receiverFinished = false;
  bool _receiverFinishedViaRelay = false;
  bool _transferred = false;
  String? _acceptedReceiverDeviceId;
  String? _acceptedReceiverName;
  String? _acceptedReceiverAppDeviceId;
  String? _acceptedReceiverPlatform;

  bool get receiverFinished => _receiverFinished;
  bool get transferred => _transferred;
  bool get relayFallbackActive => _relayFallbackActive;
  String? get acceptedReceiverDeviceId => _acceptedReceiverDeviceId;
  String? get acceptedReceiverName => _acceptedReceiverName;
  String? get acceptedReceiverAppDeviceId => _acceptedReceiverAppDeviceId;
  String? get acceptedReceiverPlatform => _acceptedReceiverPlatform;
  String get diagnosticReport => _diagnostics.report();

  void recordNativeFinalizationFailure(Object error) {
    _diagnostics.event('server.nativeFinalization.error', {'error': '$error'});
  }

  Future<String> captureDiagnosticReport() async {
    if (descriptor.relayOnly || _closed) return _diagnostics.report();
    try {
      final status = await _bridge.statusFolder(descriptor.folderId);
      _diagnostics.status(
        'server.manualSnapshot',
        status,
        folderId: descriptor.folderId,
        force: true,
      );
    } catch (error) {
      _diagnostics.event('server.manualSnapshot.error', <String, Object?>{
        'error': '$error',
      });
    }
    return _diagnostics.report();
  }

  static Future<SyncthingAccountTransferServer> start({
    required String payload,
    void Function()? onTransferred,
    void Function(String)? onDiagnostic,
  }) async {
    const bridge = EmbeddedSyncthingBridge();
    final token = randomAccountTransferToken();
    final folderId = 'artist-workbench-bootstrap-$token';
    final diagnostics = _AccountTransferDiagnostics(role: 'source');
    diagnostics.event('server.start', <String, Object?>{
      'folderId': folderId,
      'platform': Platform.operatingSystem,
    });

    final support = await getApplicationSupportDirectory();
    final folder = Directory(
      '${support.path}${Platform.pathSeparator}account-bootstrap'
      '${Platform.pathSeparator}$folderId',
    );
    try {
      final keyBytes = randomAccountTransferBytes(32);
      final payloadFile = File(
        '${folder.path}${Platform.pathSeparator}transfer.json',
      );
      final doneFile = File(
        '${folder.path}${Platform.pathSeparator}transfer.done',
      );
      final ackFile = File(
        '${folder.path}${Platform.pathSeparator}transfer.ack',
      );

      final encryptedPayload = await encryptAccountTransferPayload(payload, keyBytes);
      final nativeId = await prepareAccountTransferNativeIdentity(
        prepare: () async {
          if (!bridge.supported) return false;
          await folder.create(recursive: true);
          final ready = await bridge.prepareFolder(
            folderId: folderId, label: '临时账号加入',
            folderPath: folder.path, force: true,
          );
          if (!ready) return false;
          await payloadFile.writeAsString(encryptedPayload, flush: true);
          await bridge.requestScanFolder(folderId);
          return true;
        },
        readIdentity: () async {
          final status = await bridge.statusFolder(folderId);
          diagnostics.status('server.initialStatus', status,
            folderId: folderId, force: true);
          return status.deviceId;
        },
        onFailure: (error) => diagnostics.event('server.nativeBootstrap.error',
          {'error': '$error'}),
      );
      final sourceDeviceId = nativeId ?? 'relay-$token';
      if (nativeId == null) {
        diagnostics.event('server.relayOnly');
      }
      onDiagnostic?.call(diagnostics.report());

      return SyncthingAccountTransferServer._(
        descriptor: AccountTransferDescriptor(
          encryptionKey: encodeAccountTransferBase64Url(keyBytes),
          sourceDeviceId: sourceDeviceId,
          folderId: folderId,
        ),
        bridge: bridge,
        folder: folder,
        payloadFile: payloadFile,
        doneFile: doneFile,
        ackFile: ackFile,
        encryptedPayload: encryptedPayload,
        diagnostics: diagnostics,
        onTransferred: onTransferred,
      );
    } catch (error) {
      diagnostics.event('server.start.error', {'error': '$error'});
      onDiagnostic?.call(diagnostics.report());
      await _cleanupBootstrapFolder(bridge, folderId, folder);
      rethrow;
    }
  }

  Future<void> acceptResponse(AccountTransferResponseCode response) async {
    _diagnostics.event('server.acceptResponse.begin', <String, Object?>{
      'folderId': response.folderId,
      'sourceDeviceId': response.sourceDeviceId,
      'receiverDeviceId': response.receiverDeviceId,
      'receiverName': response.receiverName,
      'receiverAppDeviceId': response.receiverAppDeviceId,
      'receiverPlatform': response.receiverPlatform,
    });
    if (_closed) {
      throw const FormatException('这次添加设备会话已经结束，请重新生成二维码。');
    }
    if (!await response.verifies(descriptor)) {
      _diagnostics.event('server.acceptResponse.verify.failed');
      throw const FormatException('回应码不属于当前添加设备会话，请重新扫描。');
    }
    _diagnostics.event('server.acceptResponse.verify.ok');
    if (_closed) throw const FormatException('设备加入已取消。');

    if (response.receiverDeviceId == descriptor.sourceDeviceId) {
      throw const FormatException('不能将原设备作为新设备重复加入。');
    }
    final existing = _acceptedReceiverDeviceId;
    if (existing != null && existing != response.receiverDeviceId) {
      throw const FormatException('当前二维码已经确认了另一台新设备，请重新生成二维码。');
    }

    _acceptedReceiverDeviceId = response.receiverDeviceId;
    _acceptedReceiverName = response.receiverName;
    _acceptedReceiverAppDeviceId = response.receiverAppDeviceId;
    _acceptedReceiverPlatform = response.receiverPlatform;
    _acceptedResponse = response;
    _responseAcceptedAt = DateTime.now();

    // Browsers do not have a Syncthing transport identity. Their response uses
    // the app-device ID as the temporary relay address, so skip the native
    // handshake entirely and enter the same encrypted Cloudflare fallback that
    // native clients use when Syncthing cannot bootstrap in time.
    if (descriptor.relayOnly || response.relayOnly) {
      _diagnostics.event('server.bootstrap.relayOnly', <String, Object?>{
        'receiverDeviceId': response.receiverDeviceId,
        'receiverAppDeviceId': response.receiverAppDeviceId,
      });
      if (!await _activateRelayFallback(response)) {
        throw const FormatException(
          '新设备已确认，但备用连接暂时不可用，请保持两端联网后重试。',
        );
      }
      return;
    }

    // Give the native Syncthing bootstrap path a short first chance. It remains
    // the preferred path, but account adoption must not fail just because the
    // temporary folder cannot complete its handshake on this network.
    final nativeDeadline = DateTime.now().add(const Duration(seconds: 10));
    String? lastRemoteState;
    String? lastFolderError;
    Object? nativeFailure;
    var attempt = 0;
    while (!_closed && DateTime.now().isBefore(nativeDeadline)) {
      attempt++;
      try {
        await _bridge.pairFolder(
          folderId: descriptor.folderId,
          deviceId: response.receiverDeviceId,
          name: response.receiverName,
        );
        await _bridge.setFolderPaused(
          folderId: descriptor.folderId,
          paused: false,
        );
        await _bridge.requestScanFolder(descriptor.folderId);

        final status = await _bridge.statusFolder(descriptor.folderId);
        _diagnostics.status(
          'server.acceptResponse.status',
          status,
          folderId: descriptor.folderId,
        );
        lastRemoteState =
            status.remoteFolderStates[response.receiverDeviceId]?.trim();
        if (status.folderErrors.isNotEmpty) {
          lastFolderError = status.folderErrors.first;
        }

        final connected = status.connectedDeviceIds.contains(
          response.receiverDeviceId,
        );
        if (connected && lastRemoteState == 'valid') {
          _diagnostics.event(
            'server.acceptResponse.folder.valid',
            <String, Object?>{
              'attempt': attempt,
              'receiverDeviceId': response.receiverDeviceId,
            },
          );
          await _bridge.requestScanFolder(descriptor.folderId);
          return;
        }
      } catch (error) {
        nativeFailure = error;
        _diagnostics.event('server.nativeBootstrap.error', <String, Object?>{
          'attempt': attempt,
          'error': '$error',
        });
        break;
      }

      await Future<void>.delayed(const Duration(milliseconds: 750));
    }

    if (_closed) {
      _diagnostics.event('server.acceptResponse.closed');
      throw const FormatException('这次添加设备会话已经结束，请重新生成二维码。');
    }

    _diagnostics.event('server.nativeBootstrap.fallback', <String, Object?>{
      'attempts': attempt,
      'lastRemoteState': lastRemoteState,
      'lastFolderError': lastFolderError,
      'nativeFailure': nativeFailure == null ? null : '$nativeFailure',
    });
    if (await _activateRelayFallback(response)) {
      return;
    }

    if (nativeFailure != null) {
      throw FormatException('临时账号连接失败：$nativeFailure');
    }
    if (lastFolderError != null && lastFolderError.isNotEmpty) {
      throw FormatException('临时账号同步目录建立失败：$lastFolderError');
    }
    throw FormatException(
      '临时账号连接没有完成'
      '${lastRemoteState == null || lastRemoteState.isEmpty ? '' : '（状态：$lastRemoteState）'}，'
      '并且备用连接也暂时不可用。',
    );
  }

  Future<bool> _activateRelayFallback(
    AccountTransferResponseCode response,
  ) async {
    if (_closed) return false;
    try {
      var relay = _relaySession;
      if (relay == null || !relay.connected) {
        await relay?.close();
        relay = await AccountTransferRelaySession.connect(
          descriptor: descriptor,
          localDeviceId: descriptor.sourceDeviceId,
          onFrame: _handleRelayFrame,
        );
        if (_closed) {
          await relay.close();
          return false;
        }
        _relaySession = relay;
      }
      if (_closed) return false;
      _relayReceiverDeviceId = response.receiverDeviceId;
      _relayFallbackActive = true;
      _diagnostics.event('server.relay.connected', <String, Object?>{
        'receiverDeviceId': response.receiverDeviceId,
      });
      _publishRelayPayload();
      return true;
    } catch (error) {
      _diagnostics.event('server.relay.connect.error', <String, Object?>{
        'error': '$error',
      });
      return false;
    }
  }

  void _publishRelayPayload() {
    final relay = _relaySession;
    final receiverDeviceId = _relayReceiverDeviceId;
    if (!_relayFallbackActive ||
        relay == null ||
        !relay.connected ||
        receiverDeviceId == null) {
      return;
    }
    relay.publish(
      targetDeviceId: receiverDeviceId,
      frame: AccountTransferRelayFrame(
        type: 'payload',
        folderId: descriptor.folderId,
        receiverDeviceId: receiverDeviceId,
        body: _encryptedPayload,
      ),
    );
    _lastRelayPayloadPublishAt = DateTime.now();
    _diagnostics.event('server.relay.payload.publish');
  }

  Future<void> _handleRelayFrame(AccountTransferRelayFrame frame) async {
    final receiverDeviceId = _acceptedReceiverDeviceId;
    if (_closed ||
        receiverDeviceId == null ||
        frame.receiverDeviceId != receiverDeviceId ||
        frame.type != 'done') {
      return;
    }
    try {
      final clear = await decryptAccountTransferPayload(
        frame.body,
        descriptor.encryptionKey,
      );
      final expected = accountTransferRelayControlMessage(
        type: 'done',
        folderId: descriptor.folderId,
        receiverDeviceId: receiverDeviceId,
      );
      if (clear != expected) return;
      _receiverFinishedViaRelay = true;
      if (!_receiverFinished) {
        _receiverFinished = true;
        _diagnostics.event('server.relay.done.received');
      }
      // The receiver retries its authenticated done frame until acknowledged.
      // A dropped final ACK must not require another permanent registration.
      final ack = _relayAckBody;
      if (_transferred && ack != null && _relaySession?.connected == true) {
        _relaySession!.publish(
          targetDeviceId: receiverDeviceId,
          frame: AccountTransferRelayFrame(
            type: 'ack', folderId: descriptor.folderId,
            receiverDeviceId: receiverDeviceId, body: ack,
          ),
        );
        _diagnostics.event('server.relay.ack.republish');
      }
    } catch (error) {
      _diagnostics.event('server.relay.done.invalid', <String, Object?>{
        'error': '$error',
      });
    }
  }

  Future<void> poll() async {
    if (_closed || _transferred) return;

    if (!_relayFallbackActive && !descriptor.relayOnly &&
        _acceptedResponse?.relayOnly != true) {
      try {
        final status = await _bridge.statusFolder(descriptor.folderId);
        _diagnostics.status(
          'server.poll.status',
          status,
          folderId: descriptor.folderId,
        );
      } catch (error) {
        _diagnostics.event('server.poll.status.error', <String, Object?>{
          'error': '$error',
        });
      }

      if (_acceptedReceiverDeviceId != null) {
        try {
          await _bridge.requestScanFolder(descriptor.folderId);
        } catch (error) {
          _diagnostics.event('server.poll.scan.error', <String, Object?>{
            'error': '$error',
            'relayFallbackActive': _relayFallbackActive,
          });
          if (!_relayFallbackActive && _acceptedResponse != null) {
            await _activateRelayFallback(_acceptedResponse!);
          }
        }
      }
    }

    final acceptedResponse = _acceptedResponse;
    final acceptedAt = _responseAcceptedAt;
    if (!_relayFallbackActive &&
        !_receiverFinished &&
        acceptedResponse != null &&
        acceptedAt != null &&
        DateTime.now().difference(acceptedAt) >= const Duration(seconds: 15)) {
      _diagnostics.event('server.relay.fallback.afterDeliveryDelay');
      await _activateRelayFallback(acceptedResponse);
    }

    if (_relayFallbackActive && !_receiverFinished) {
      final last = _lastRelayPayloadPublishAt;
      if (last == null ||
          DateTime.now().difference(last) >= const Duration(seconds: 2)) {
        try {
          _publishRelayPayload();
        } catch (error) {
          _diagnostics.event('server.relay.payload.error', <String, Object?>{
            'error': '$error',
          });
        }
      }
    }

    if (!descriptor.relayOnly && _acceptedResponse?.relayOnly != true &&
        !_receiverFinished && await _doneFile.exists()) {
      _receiverFinished = true;
      _diagnostics.event('server.receiverFinished.detected');
    }
  }

  Future<void> completeTransfer() async {
    if (_closed || _transferred) return;
    if (!_receiverFinished) {
      throw StateError('新设备尚未确认收到账号数据。');
    }
    final receiverDeviceId = _acceptedReceiverDeviceId;
    if (receiverDeviceId == null) {
      throw StateError('新设备身份尚未确认。');
    }

    _diagnostics.event('server.completeTransfer.begin');
    var nativeAckSent = false;
    if (!_receiverFinishedViaRelay && !descriptor.relayOnly &&
        _acceptedResponse?.relayOnly != true) {
      try {
        await _ackFile.writeAsString('ack', flush: true);
        _diagnostics.event('server.ackFile.write.ok');
        await _bridge.requestScanFolder(descriptor.folderId);
        _diagnostics.event('server.completeTransfer.scan.ok');
        nativeAckSent = true;
      } catch (error) {
        _diagnostics.event('server.completeTransfer.nativeAck.error', <String, Object?>{
          'error': '$error',
          'relayFallbackActive': _relayFallbackActive,
        });
        if (_relaySession?.connected != true &&
            !await _activateRelayFallback(_acceptedResponse!)) {
          rethrow;
        }
      }
    }

    if (_relayFallbackActive && !nativeAckSent &&
        _relaySession?.connected != true &&
        !await _activateRelayFallback(_acceptedResponse!)) {
      throw StateError('备用设备连接已经断开，请保持两台设备在线后重试。');
    }
    final relay = _relaySession;
    if (_relayFallbackActive && relay != null && relay.connected) {
      final keyBytes = decodeAccountTransferKey(descriptor.encryptionKey);
      if (keyBytes == null) {
        throw const FormatException('设备加入二维码的加密密钥无效。');
      }
      final body = await encryptAccountTransferPayload(
        accountTransferRelayControlMessage(
          type: 'ack',
          folderId: descriptor.folderId,
          receiverDeviceId: receiverDeviceId,
        ),
        keyBytes,
      );
      _relayAckBody = body;
      relay.publish(
        targetDeviceId: receiverDeviceId,
        frame: AccountTransferRelayFrame(
          type: 'ack',
          folderId: descriptor.folderId,
          receiverDeviceId: receiverDeviceId,
          body: body,
        ),
      );
      _diagnostics.event('server.relay.ack.publish');
    }

    _transferred = true;
    _diagnostics.event('server.completeTransfer.done');
    _onTransferred?.call();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _diagnostics.event('server.close.begin');
    final relay = _relaySession;
    _relaySession = null;
    try {
      await relay?.close();
    } catch (_) {}
    try {
      await _bridge.removeFolderById(descriptor.folderId);
      _diagnostics.event('server.close.removeFolder.ok');
    } catch (error) {
      _diagnostics.event('server.close.removeFolder.error', {'error': '$error'});
    } finally {
      try {
        if (await _payloadFile.exists()) await _payloadFile.delete();
        if (await _doneFile.exists()) await _doneFile.delete();
        if (await _ackFile.exists()) await _ackFile.delete();
        if (await _folder.exists()) await _folder.delete(recursive: true);
      } catch (_) {}
    }
  }
}

class SyncthingAccountTransferClient {
  const SyncthingAccountTransferClient();

  Future<SyncthingAccountTransferClientSession> start(
    AccountTransferDescriptor descriptor, {
    void Function(String)? onDiagnostic,
  }) async {
    const bridge = EmbeddedSyncthingBridge();

    final diagnostics = _AccountTransferDiagnostics(role: 'receiver');
    diagnostics.event('client.start', <String, Object?>{
      'folderId': descriptor.folderId,
      'sourceDeviceId': descriptor.sourceDeviceId,
      'platform': Platform.operatingSystem,
    });

    final support = await getApplicationSupportDirectory();
    final folder = Directory(
      '${support.path}${Platform.pathSeparator}account-bootstrap'
      '${Platform.pathSeparator}${descriptor.folderId}',
    );
    try {
      final payloadFile = File(
        '${folder.path}${Platform.pathSeparator}transfer.json',
      );
      final doneFile = File(
        '${folder.path}${Platform.pathSeparator}transfer.done',
      );
      final ackFile = File(
        '${folder.path}${Platform.pathSeparator}transfer.ack',
      );

      final device = await DeviceDescriptor.current();
      final token = randomAccountTransferToken();
      final nativeId = descriptor.relayOnly ? null :
          await prepareAccountTransferNativeIdentity(
        prepare: () async {
          if (!bridge.supported) return false;
          await folder.create(recursive: true);
          return bridge.prepareFolder(
            folderId: descriptor.folderId, label: '临时账号加入',
            folderPath: folder.path, force: true,
          );
        },
        readIdentity: () async {
          final status = await bridge.statusFolder(descriptor.folderId);
          diagnostics.status('client.initialStatus', status,
            folderId: descriptor.folderId, force: true);
          return status.deviceId;
        },
        onFailure: (error) => diagnostics.event('client.nativeBootstrap.error',
          {'error': '$error'}),
      );
      final provisionalAppDeviceId = nativeId == null ? 'relay-$token' : token;
      final receiverDeviceId = nativeId ?? provisionalAppDeviceId;
      if (nativeId == null) diagnostics.event('client.relayOnly');
      final response = await AccountTransferResponseCode.create(
        descriptor: descriptor,
        receiverDeviceId: receiverDeviceId,
        receiverName: device.name,
        receiverAppDeviceId: provisionalAppDeviceId,
        receiverPlatform: device.platform,
      );
      diagnostics.event('client.response.created', <String, Object?>{
        'receiverDeviceId': receiverDeviceId,
        'receiverName': device.name,
        'receiverAppDeviceId': provisionalAppDeviceId,
        'receiverPlatform': device.platform,
      });

      final session = SyncthingAccountTransferClientSession._(
        descriptor: descriptor,
        response: response,
        bridge: bridge,
        folder: folder,
        payloadFile: payloadFile,
        doneFile: doneFile,
        ackFile: ackFile,
        diagnostics: diagnostics,
      );
      final relayReady = await session._startRelayListener();
      if (response.relayOnly) {
        if (!relayReady) {
          await session.close();
          throw const FormatException('本机同步核心与备用连接均无法启动，请检查网络后重试。');
        }
        onDiagnostic?.call(diagnostics.report());
        return session;
      }

      diagnostics.event('client.pairSource.begin', <String, Object?>{
        'sourceDeviceId': descriptor.sourceDeviceId,
        'relayReady': relayReady,
      });
      try {
        await bridge.pairFolder(
          folderId: descriptor.folderId,
          deviceId: descriptor.sourceDeviceId,
          name: '原设备',
        );
        diagnostics.event('client.pairSource.ok');
        final afterPairStatus = await bridge.statusFolder(descriptor.folderId);
        diagnostics.status(
          'client.afterPairStatus',
          afterPairStatus,
          folderId: descriptor.folderId,
          force: true,
        );
      } catch (error) {
        diagnostics.event('client.pairSource.error', <String, Object?>{
          'error': '$error',
          'relayReady': relayReady,
        });
        if (!relayReady) {
          await session.close();
          rethrow;
        }
      }

      onDiagnostic?.call(diagnostics.report());
      return session;
    } catch (error) {
      diagnostics.event('client.start.error', {'error': '$error'});
      onDiagnostic?.call(diagnostics.report());
      await _cleanupBootstrapFolder(bridge, descriptor.folderId, folder);
      rethrow;
    }
  }
}

Future<void> _cleanupBootstrapFolder(
  EmbeddedSyncthingBridge bridge,
  String folderId,
  Directory folder,
) async {
  try {
    await bridge.removeFolderById(folderId);
  } catch (_) {}
  try {
    if (await folder.exists()) await folder.delete(recursive: true);
  } catch (_) {}
}

bool isDeferredSyncthingBackgroundStartError(Object error) {
  final message = error is PlatformException
      ? '${error.message ?? ''} ${error.details ?? ''}'
      : '$error';
  if (error is PlatformException && error.code != 'SYNCTHING_ERROR') {
    return false;
  }
  return message.contains('APP_BACKGROUND_START_DEFERRED') ||
      (message.contains('Not allowed to start service') &&
          message.contains('app is in background'));
}


class SyncthingAccountTransferClientSession implements AccountTransferClientSession {
  SyncthingAccountTransferClientSession._({
    required this.descriptor,
    required this.response,
    required EmbeddedSyncthingBridge bridge,
    required Directory folder,
    required File payloadFile,
    required File doneFile,
    required File ackFile,
    required _AccountTransferDiagnostics diagnostics,
  }) : _bridge = bridge,
       _folder = folder,
       _payloadFile = payloadFile,
       _doneFile = doneFile,
       _ackFile = ackFile,
       _diagnostics = diagnostics;

  final AccountTransferDescriptor descriptor;
  @override
  final AccountTransferResponseCode response;
  final EmbeddedSyncthingBridge _bridge;
  final Directory _folder;
  final File _payloadFile;
  final File _doneFile;
  final File _ackFile;
  final _AccountTransferDiagnostics _diagnostics;

  late final AccountTransferRelayReceiver _relayReceiver =
      AccountTransferRelayReceiver(
        descriptor: descriptor,
        response: response,
        onDiagnostic: (event, [details]) =>
            _diagnostics.event(event, details ?? const <String, Object?>{}),
      );
  bool _closed = false;

  bool get relayAvailable => _relayReceiver.connected;
  bool get relayFallbackObserved => _relayReceiver.payloadObserved;
  String? get _relayClearPayload => _relayReceiver.clearPayload;
  String get diagnosticReport => _diagnostics.report();

  Future<bool> _startRelayListener() async {
    try {
      await _relayReceiver.connect();
      return true;
    } catch (error) {
      _diagnostics.event('client.relay.connect.error', <String, Object?>{
        'error': '$error',
      });
      return false;
    }
  }

  Future<String> _finishRelayReceive(String clear) =>
      _relayReceiver.finishReceive(clear);

  @override
  Future<String> captureDiagnosticReport() async {
    if (response.relayOnly || _closed) return _diagnostics.report();
    try {
      final status = await _bridge.statusFolder(descriptor.folderId);
      _diagnostics.status(
        'client.manualSnapshot',
        status,
        folderId: descriptor.folderId,
        force: true,
      );
    } catch (error) {
      _diagnostics.event('client.manualSnapshot.error', <String, Object?>{
        'error': '$error',
      });
    }
    return _diagnostics.report();
  }

  Future<AccountTransferStatus> transferStatus() async {
    final status = await _bridge.statusFolder(descriptor.folderId);
    _diagnostics.status(
      'client.status',
      status,
      folderId: descriptor.folderId,
    );
    final sourceConnected = status.connectedDeviceIds.contains(
      descriptor.sourceDeviceId,
    );
    final remoteFolderState =
        status.remoteFolderStates[descriptor.sourceDeviceId]?.trim();
    return (
      sourceConnected: sourceConnected,
      folderReady: sourceConnected && remoteFolderState == 'valid',
      remoteFolderState: remoteFolderState,
      folderState: status.folderState,
      folderErrors: status.folderErrors,
      progress: status.syncProgress,
    );
  }

  Future<Map<String, dynamic>?> transferProgress() async {
    return (await transferStatus()).progress;
  }

  Future<void> _runBridgeOperation(
    String operation,
    Future<void> Function() action,
  ) async {
    while (!_closed) {
      try {
        await action();
        return;
      } catch (error) {
        if (!isDeferredSyncthingBackgroundStartError(error) ||
            relayAvailable) {
          rethrow;
        }
        _diagnostics.event(
          'client.backgroundStart.deferred',
          <String, Object?>{
            'operation': operation,
            'error': '$error',
          },
        );
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    throw const FormatException('设备加入已取消。');
  }

  @override
  Future<String> receive({
    Duration timeout = const Duration(minutes: 5),
    void Function(AccountTransferStatus status)? onStatus,
  }) async {
    if (response.relayOnly) {
      return _relayReceiver.receive(timeout: timeout);
    }
    final overallDeadline = DateTime.now().add(timeout);
    DateTime? folderHandshakeDeadline;
    DateTime? payloadDeadline;
    var sourceConnected = false;
    var folderReady = false;
    var repairTick = 0;

    _diagnostics.event('client.receive.begin');
    while (!_closed) {
      final relayPayloadAtLoopStart = _relayClearPayload;
      if (relayPayloadAtLoopStart != null) {
        _diagnostics.event('client.relay.takeover');
        return _finishRelayReceive(relayPayloadAtLoopStart);
      }

      AccountTransferStatus? status;
      try {
        await _runBridgeOperation(
          'receive.scan',
          () => _bridge.requestScanFolder(descriptor.folderId),
        );
        status = await transferStatus();
        onStatus?.call(status);
      } catch (error) {
        _diagnostics.event('client.nativeBootstrap.error', <String, Object?>{
          'error': '$error',
          'relayAvailable': relayAvailable,
        });
        if (!relayAvailable) rethrow;
      }

      if (status != null) {
        if (status.sourceConnected && !sourceConnected) {
          sourceConnected = true;
          folderHandshakeDeadline = DateTime.now().add(
            const Duration(seconds: 45),
          );
          _diagnostics.event('client.sourceConnected', <String, Object?>{
            'sourceDeviceId': descriptor.sourceDeviceId,
            'remoteFolderState': status.remoteFolderState,
          });
        }

        if (status.folderReady && !folderReady) {
          folderReady = true;
          payloadDeadline = DateTime.now().add(const Duration(minutes: 3));
          _diagnostics.event('client.folderReady');
        }

        if (sourceConnected && !folderReady && repairTick++ % 4 == 0) {
          _diagnostics.event('client.repair.begin', <String, Object?>{
            'remoteFolderState': status.remoteFolderState,
          });
          try {
            await _runBridgeOperation(
              'repair.pairFolder',
              () => _bridge.pairFolder(
                folderId: descriptor.folderId,
                deviceId: descriptor.sourceDeviceId,
                name: '原设备',
              ),
            );
            _diagnostics.event('client.repair.pairFolder.ok');
            await _runBridgeOperation(
              'repair.unpause',
              () => _bridge.setFolderPaused(
                folderId: descriptor.folderId,
                paused: false,
              ),
            );
            _diagnostics.event('client.repair.unpause.ok');
            await _runBridgeOperation(
              'repair.scan',
              () => _bridge.requestScanFolder(descriptor.folderId),
            );
            _diagnostics.event('client.repair.scan.ok');
            status = await transferStatus();
            onStatus?.call(status);
            if (status.folderReady) {
              folderReady = true;
              payloadDeadline = DateTime.now().add(const Duration(minutes: 3));
            }
          } catch (error) {
            _diagnostics.event('client.repair.error', <String, Object?>{
              'error': '$error',
              'relayAvailable': relayAvailable,
            });
            if (!relayAvailable) rethrow;
          }
        }

        final folderErrors = status?.folderErrors ?? const <String>[];
        if (folderErrors.isNotEmpty) {
          _diagnostics.event('client.folderError', <String, Object?>{
            'errors': folderErrors,
            'relayAvailable': relayAvailable,
          });
          if (!relayAvailable) {
            throw FormatException(
              '临时账号目录同步失败：${folderErrors.first}',
            );
          }
        }
      }

      final relayPayload = _relayClearPayload;
      if (relayPayload != null) {
        _diagnostics.event('client.relay.takeover');
        return _finishRelayReceive(relayPayload);
      }

      if (await _payloadFile.exists()) {
        _diagnostics.event('client.payload.detected');
        final encrypted = await _payloadFile.readAsString();
        final clear = await decryptAccountTransferPayload(
          encrypted,
          descriptor.encryptionKey,
        );

        await _doneFile.writeAsString('done', flush: true);
        _diagnostics.event('client.doneFile.write.ok');
        try {
          await _runBridgeOperation(
            'done.scan',
            () => _bridge.requestScanFolder(descriptor.folderId),
          );
          _diagnostics.event('client.doneFile.scan.ok');
        } catch (error) {
          _diagnostics.event('client.doneFile.scan.error', <String, Object?>{
            'error': '$error',
            'relayAvailable': relayAvailable,
          });
          if (!relayAvailable) rethrow;
        }

        final ackDeadline = DateTime.now().add(const Duration(minutes: 2));
        while (!_closed && DateTime.now().isBefore(ackDeadline)) {
          try {
            await _runBridgeOperation(
              'ack.scan',
              () => _bridge.requestScanFolder(descriptor.folderId),
            );
          } catch (error) {
            _diagnostics.event('client.ack.scan.error', <String, Object?>{
              'error': '$error',
              'relayAvailable': relayAvailable,
            });
            if (!relayAvailable) rethrow;
          }
          if (await _ackFile.exists()) {
            _diagnostics.event('client.ack.detected');
            return clear;
          }
          final fallbackPayload = _relayClearPayload;
          if (fallbackPayload != null) {
            _diagnostics.event('client.relay.takeover.afterNativePayload');
            return _finishRelayReceive(fallbackPayload);
          }
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        if (_closed) {
          throw const FormatException('设备加入已取消。');
        }
        _diagnostics.event('client.ack.timeout');
        throw const FormatException(
          '账号数据已经收到，但原设备没有完成最终确认。'
          '请确认原设备仍在连接中并保持联网后重试。',
        );
      }

      if (!DateTime.now().isBefore(overallDeadline)) {
        _diagnostics.event('client.bootstrap.timeout', <String, Object?>{
          'sourceConnected': sourceConnected,
          'folderReady': folderReady,
          'relayAvailable': relayAvailable,
          'relayPayloadObserved': _relayReceiver.payloadObserved,
        });
        throw const FormatException(
          '等待原设备确认超时。请确认两台设备仍在连接中并保持联网。',
        );
      }

      if (sourceConnected &&
          !folderReady &&
          folderHandshakeDeadline != null &&
          !DateTime.now().isBefore(folderHandshakeDeadline)) {
        final state = status?.remoteFolderState;
        _diagnostics.event('client.folderHandshake.timeout', <String, Object?>{
          'remoteFolderState': state,
          'relayAvailable': relayAvailable,
        });
        if (!relayAvailable) {
          if (state == 'paused') {
            throw const FormatException(
              '已经连接原设备，但临时账号同步目录在原设备上处于暂停状态。',
            );
          }
          if (state == 'notSharing') {
            throw const FormatException(
              '已经连接原设备，但原设备没有真正共享临时账号目录。',
            );
          }
          throw FormatException(
            '已经连接原设备，但临时账号目录没有完成同步握手'
            '${state == null || state.isEmpty ? '' : '（状态：$state）'}。',
          );
        }
        // Do not keep firing the same native timeout while the encrypted relay
        // is still available as the bootstrap fallback.
        folderHandshakeDeadline = null;
      }

      if (folderReady &&
          payloadDeadline != null &&
          !DateTime.now().isBefore(payloadDeadline)) {
        _diagnostics.event('client.payload.timeout', <String, Object?>{
          'relayAvailable': relayAvailable,
        });
        if (!relayAvailable) {
          throw const FormatException(
            '临时账号同步目录已经对接成功，但账号数据仍没有传过来。',
          );
        }
        payloadDeadline = null;
      }

      await Future<void>.delayed(const Duration(seconds: 1));
    }

    _diagnostics.event('client.receive.cancelled');
    throw const FormatException('设备加入已取消。');
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _diagnostics.event('client.close.begin');
    try {
      await _relayReceiver.close();
    } catch (_) {}
    try {
      await _bridge.removeFolderById(descriptor.folderId);
      _diagnostics.event('client.close.removeFolder.ok');
    } catch (error) {
      _diagnostics.event('client.close.removeFolder.error', {'error': '$error'});
    } finally {
      try {
        if (await _folder.exists()) await _folder.delete(recursive: true);
      } catch (_) {}
    }
  }
}
