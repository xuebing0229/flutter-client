import 'account_transfer_protocol.dart';

/// Encrypted receiver shared by the native fallback and web transport.
class AccountTransferRelayReceiver {
  AccountTransferRelayReceiver({
    required this.descriptor,
    required this.response,
    this.onDiagnostic,
  });

  final AccountTransferDescriptor descriptor;
  final AccountTransferResponseCode response;
  final void Function(String, [Map<String, Object?>?])? onDiagnostic;
  AccountTransferRelaySession? _relay;
  String? clearPayload;
  bool payloadObserved = false;
  bool ackReceived = false;
  bool _closed = false;

  bool get connected => _relay?.connected == true;

  Future<void> connect() async {
    final relay = await AccountTransferRelaySession.connect(
      descriptor: descriptor,
      localDeviceId: response.receiverDeviceId,
      onFrame: _handleRelayFrame,
    );
    if (_closed) {
      await relay.close();
      throw const FormatException('设备加入已取消。');
    }
    _relay = relay;
    onDiagnostic?.call('client.relay.connected');
  }

  Future<void> _handleRelayFrame(AccountTransferRelayFrame frame) async {
    if (_closed || frame.receiverDeviceId != response.receiverDeviceId) return;
    try {
      if (frame.type == 'payload') {
        final clear = await decryptAccountTransferPayload(
          frame.body,
          descriptor.encryptionKey,
        );
        clearPayload = clear;
        payloadObserved = true;
        onDiagnostic?.call('client.relay.payload.received');
        return;
      }
      if (frame.type == 'ack') {
        final clear = await decryptAccountTransferPayload(
          frame.body,
          descriptor.encryptionKey,
        );
        final expected = accountTransferRelayControlMessage(
          type: 'ack',
          folderId: descriptor.folderId,
          receiverDeviceId: response.receiverDeviceId,
        );
        if (clear == expected) {
          ackReceived = true;
          onDiagnostic?.call('client.relay.ack.received');
        }
      }
    } catch (error) {
      onDiagnostic?.call('client.relay.frame.invalid', <String, Object?>{
        'type': frame.type,
        'error': '$error',
      });
    }
  }


  Future<String> finishReceive(String clear, {Future<bool> Function()? nativeAck, Future<void> Function()? requestScan}) async {
    final relay = _relay;
    if (relay == null || !relay.connected) {
      throw const FormatException('备用设备连接已经断开，请保持两台设备在线后重试。');
    }
    final keyBytes = decodeAccountTransferKey(descriptor.encryptionKey);
    if (keyBytes == null) {
      throw const FormatException('设备加入二维码的加密密钥无效。');
    }
    final doneBody = await encryptAccountTransferPayload(
      accountTransferRelayControlMessage(
        type: 'done',
        folderId: descriptor.folderId,
        receiverDeviceId: response.receiverDeviceId,
      ),
      keyBytes,
    );
    final ackDeadline = DateTime.now().add(const Duration(minutes: 2));
    var lastDonePublishAt = DateTime.fromMillisecondsSinceEpoch(0);
    while (!_closed && DateTime.now().isBefore(ackDeadline)) {
      if (ackReceived) return clear;
      if (DateTime.now().difference(lastDonePublishAt) >=
          const Duration(seconds: 1)) {
        relay.publish(
          targetDeviceId: descriptor.sourceDeviceId,
          frame: AccountTransferRelayFrame(
            type: 'done',
            folderId: descriptor.folderId,
            receiverDeviceId: response.receiverDeviceId,
            body: doneBody,
          ),
        );
        lastDonePublishAt = DateTime.now();
        onDiagnostic?.call('client.relay.done.publish');
      }
      if (nativeAck != null && await nativeAck()) {
        onDiagnostic?.call('client.nativeAck.detected.afterRelay');
        return clear;
      }
      try {
        await requestScan?.call();
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (_closed) {
      throw const FormatException('设备加入已取消。');
    }
    throw const FormatException(
      '账号数据已经通过备用连接收到，但原设备没有完成最终确认。'
      '请让原设备继续停留在“添加设备”页面后重试。',
    );
  }


  Future<String> receive({Duration timeout = const Duration(minutes: 5)}) async {
    final deadline = DateTime.now().add(timeout);
    while (!_closed && DateTime.now().isBefore(deadline)) {
      final clear = clearPayload;
      if (clear != null) return finishReceive(clear);
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (_closed) throw const FormatException('设备加入已取消。');
    throw const FormatException(
      '等待原设备确认超时。请确认原设备仍停留在“添加设备”页面并保持联网。',
    );
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final relay = _relay;
    _relay = null;
    await relay?.close();
  }
}
