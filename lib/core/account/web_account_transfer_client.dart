import 'account_transfer_protocol.dart';
import 'account_transfer_relay_receiver.dart';

class WebAccountTransferClient {
  const WebAccountTransferClient();

  Future<WebAccountTransferClientSession> start(
    AccountTransferDescriptor descriptor, {
    String receiverName = '网页设备',
  }) async {
    final normalizedName = receiverName.trim();
    if (normalizedName.isEmpty) {
      throw const FormatException('网页设备名称无效。');
    }

    final appDeviceId = 'web-${randomAccountTransferToken()}';
    final response = await AccountTransferResponseCode.create(
      descriptor: descriptor,
      receiverDeviceId: appDeviceId,
      receiverName: normalizedName,
      receiverAppDeviceId: appDeviceId,
      receiverPlatform: 'web',
    );

    final session = WebAccountTransferClientSession._(
      descriptor: descriptor,
      response: response,
    );
    await session._connect();
    return session;
  }
}

class WebAccountTransferClientSession implements AccountTransferClientSession {
  WebAccountTransferClientSession._({
    required this.descriptor,
    required this.response,
  });

  final AccountTransferDescriptor descriptor;
  @override
  final AccountTransferResponseCode response;

  late final AccountTransferRelayReceiver _receiver =
      AccountTransferRelayReceiver(descriptor: descriptor, response: response);

  bool get connected => _receiver.connected;

  Future<void> _connect() async {
    try {
      await _receiver.connect();
    } catch (error) {
      if (error is FormatException) rethrow;
      throw FormatException('网页设备无法连接在线同步通道：$error');
    }
  }

  @override
  Future<String> receive({
    Duration timeout = const Duration(minutes: 5),
    void Function(AccountTransferStatus status)? onStatus,
  }) => _receiver.receive(timeout: timeout);

  @override
  Future<String> captureDiagnosticReport() async =>
      '网页设备连接：connected=$connected, received=${_receiver.payloadObserved}, ack=${_receiver.ackReceived}';

  @override
  Future<void> close() => _receiver.close();
}
