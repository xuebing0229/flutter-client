import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import '../../../core/theme/guild_layered_material.dart';
import '../../../core/user_error_message.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../core/account/account_models.dart';
import '../../../core/account/account_share_connection.dart';
import '../../../core/build/build_channel.dart';
import 'account_pairing_widgets.dart';
import '../../../core/account/account_transfer_service.dart';
import '../../../core/account/qr_image_decoder.dart';
import '../../../core/portability/data_portability_file_bridge.dart';
import '../../../core/sync/sync_coordinator.dart';
import '../../shared/presentation/layout_spacing.dart';
import '../../shared/presentation/workspace_stats_card.dart';

class ShareAccountDevicePage extends StatefulWidget {
  const ShareAccountDevicePage({
    required this.connection,
    required this.syncCoordinator,
    super.key,
  });

  final AccountShareConnection connection;
  final SyncCoordinator syncCoordinator;

  @override
  State<ShareAccountDevicePage> createState() => _ShareAccountDevicePageState();
}

class _ShareAccountDevicePageState extends State<ShareAccountDevicePage> {
  static const DataPortabilityFileBridge _fileBridge =
      DataPortabilityFileBridge();

  final TextEditingController _responseCodeController = TextEditingController();

  AccountShareConnection get _connection => widget.connection;
  SyncthingAccountTransferServer? get _server => _connection.server;
  String? get _error => _connection.error;
  bool get _transferred => _connection.completed;
  bool get _receiverConfirmed => _connection.receiverConfirmed;
  bool get _responseBusy => _connection.responseBusy;
  bool _pairingBusy = false;
  bool _loadingRevokedResidue = true;
  bool _cleaningRevokedResidue = false;
  List<AccountDevice> _unacknowledgedRevokedDevices = const <AccountDevice>[];

  @override
  void initState() {
    super.initState();
    unawaited(_loadRevokedResidue());
    _connection.addListener(_onConnectionChanged);
  }

  void _onConnectionChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadRevokedResidue() async {
    try {
      final devices =
          await widget.syncCoordinator.unacknowledgedRevokedDevices();
      if (!mounted) return;
      setState(() {
        _unacknowledgedRevokedDevices = devices;
        _loadingRevokedResidue = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingRevokedResidue = false);
    }
  }

  Future<void> _forceCleanRevokedResidue(AccountDevice device) async {
    if (_cleaningRevokedResidue) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => GuildAlertDialog(
        title: const Text('确认清理旧设备残留？'),
        content: Text(
          '仅当“${device.name}”上的冒险者公会已经被卸载、设备丢失，'
          '或确定永远不会再打开旧安装时使用。\n\n'
          '清理后会立即停止向旧安装共享同步目录；如果它只是暂时离线，'
          '请取消并让它以后正常上线接收解绑记录。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('确认清理'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _cleaningRevokedResidue = true);
    try {
      await widget.syncCoordinator.forceFinalizeRevokedDevice(device.id);
      await _loadRevokedResidue();
      if (mounted) _message('旧设备残留已清理，可以继续添加新设备。');
    } catch (error) {
      if (mounted) _message(userErrorMessage(error, action: '清理旧设备残留失败'));
    } finally {
      if (mounted) setState(() => _cleaningRevokedResidue = false);
    }
  }

  Future<String?> _scanOrPickCode() async {
    if (Platform.isWindows) {
      final path = await _fileBridge.pickQrImage();
      if (!mounted || path == null) return null;
      final decoded = decodeQrImage(await File(path).readAsBytes());
      if (decoded.trim().isEmpty) {
        throw const FormatException('所选图片中没有识别到二维码。');
      }
      return decoded.trim();
    }

    return Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => const _ScanDeviceCodePage()),
    );
  }

  Future<void> _scanResponseCode() async {
    if (_responseBusy || _transferred) return;
    try {
      final source = await _scanOrPickCode();
      if (!mounted || source == null) return;
      await _acceptResponseFromSource(source);
    } on FormatException catch (error) {
      if (mounted) _message(userErrorMessage(error));
    } catch (error) {
      if (mounted) _message(userErrorMessage(error, action: '读取回应二维码失败'));
    }
  }

  Future<void> _acceptTypedResponse() async {
    final source = _responseCodeController.text.trim();
    if (source.isEmpty) {
      _message('请先粘贴新设备生成的回应码');
      return;
    }
    await _acceptResponseFromSource(source);
  }

  Future<void> _acceptResponseFromSource(String source) async {
    await _connection.accept(source);
    if (mounted && _receiverConfirmed) _responseCodeController.clear();
  }

  Future<void> _scanPairingCode() async {
    if (_pairingBusy) return;

    try {
      final source = await _scanOrPickCode();
      if (!mounted || source == null) return;
      await _pairFromSource(source);
    } on FormatException catch (error) {
      if (mounted) _message(userErrorMessage(error));
    } catch (error) {
      if (mounted) _message(userErrorMessage(error, action: '读取设备二维码失败'));
    }
  }

  Future<void> _pairFromSource(String source) async {
    setState(() => _pairingBusy = true);
    try {
      final pairing = AddDeviceCode.syncPairingFrom(source);
      await widget.syncCoordinator.pairFromPayload(pairing);
      if (mounted) {
        _message('已添加对方；正式同步通道会继续自动连接');
      }
    } on FormatException catch (error) {
      if (mounted) _message(userErrorMessage(error));
    } catch (error) {
      if (mounted) _message(userErrorMessage(error, action: '设备配对失败'));
    } finally {
      if (mounted) setState(() => _pairingBusy = false);
    }
  }

  Future<void> _copyPairingCode(SyncthingAccountTransferServer server) async {
    await Clipboard.setData(ClipboardData(text: _qrData(server)));
    if (mounted) _message('设备码已复制');
  }

  String _qrData(SyncthingAccountTransferServer server) {
    return AddDeviceCode(
      accountTransferPayload: server.descriptor.encode(),
      syncPairingPayload: widget.syncCoordinator.pairingPayload,
    ).encode();
  }

  Future<void> _copyDiagnostics() async {
    final report = await _connection.captureDiagnosticReport();
    await Clipboard.setData(ClipboardData(text: report));
    if (mounted) _message('原设备同步诊断已复制');
  }

  void _message(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  void dispose() {
    _responseCodeController.dispose();
    _connection.removeListener(_onConnectionChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final server = _server;

    return Scaffold(
      appBar: AppBar(title: const Text('添加设备')),
      body: AnimatedBuilder(
        animation: widget.syncCoordinator,
        builder: (context, _) {
          final pairingReady =
              widget.syncCoordinator.pairingPayload?.isNotEmpty == true;
          final currentDevice = widget.syncCoordinator.accountStore
              .syncSnapshot?.devices[widget.syncCoordinator.deviceId];

          bool isCurrentInstallationResidue(AccountDevice device) {
            final currentInstallationId = currentDevice?.installationId?.trim();
            final candidateInstallationId = device.installationId?.trim();
            if (currentInstallationId != null &&
                currentInstallationId.isNotEmpty &&
                candidateInstallationId == currentInstallationId) {
              return true;
            }
            final currentTransportId = currentDevice?.syncTransportId?.trim();
            final candidateTransportId = device.syncTransportId?.trim();
            return currentTransportId != null &&
                currentTransportId.isNotEmpty &&
                candidateTransportId == currentTransportId;
          }

          return ListView(
            padding: AppLayoutSpacing.pageScrollPadding(
              context,
              left: 18,
              top: 12,
              right: 18,
            ),
            children: [
              GuildConnectionStatus(
                status: _connection.stopping ? '正在停止'
                    : _connection.finalizing ? '正在确认设备'
                    : _transferred ? '连接完成'
                    : _connection.starting ? '正在准备连接'
                    : _receiverConfirmed ? '连接中 · 正在传输账号信息'
                    : _connection.active ? '连接中 · 等待新设备回应'
                    : '未连接',
                onStart: _connection.canStart ? () {
                  _responseCodeController.clear();
                  unawaited(_connection.start());
                } : null,
                onStop: _connection.canStop ? () {
                  _responseCodeController.clear();
                  unawaited(_connection.stop());
                } : null,
              ),
              const SizedBox(height: 12),
              if (_error != null) ...[
                GuildPairingError(message: _error!),
                const SizedBox(height: 12),
              ],
              if (_loadingRevokedResidue ||
                  _unacknowledgedRevokedDevices.isNotEmpty) ...[
                _AddDeviceCard(
                  icon: Icons.phonelink_erase_rounded,
                  title: '已解绑设备残留',
                  child: _loadingRevokedResidue
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '检测到下面这些设备已经解绑，但还没有回传解绑确认。'
                              '如果旧 App 已经被卸载/设备已丢失，它将永远无法确认，'
                              '可以在这里明确清理；只是暂时离线则不要清理。',
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 10),
                            for (final device
                                in _unacknowledgedRevokedDevices) ...[
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(
                                  Icons.devices_other_rounded,
                                ),
                                title: Text(
                                  isCurrentInstallationResidue(device)
                                      ? '${device.name}（本机旧安装）'
                                      : device.name,
                                ),
                                subtitle: Text(
                                  isCurrentInstallationResidue(device)
                                      ? '${device.platform} · 当前这台设备的历史残留'
                                      : device.platform,
                                ),
                                trailing: OutlinedButton(
                                  onPressed: _cleaningRevokedResidue
                                      ? null
                                      : () => _forceCleanRevokedResidue(device),
                                  child: const Text('清理旧残留'),
                                ),
                              ),
                            ],
                          ],
                        ),
                ),
                const SizedBox(height: 12),
              ],
              _AddDeviceCard(
                icon: Icons.qr_code_2_rounded,
                title: '第一步：让新设备扫描',
                child: Column(
                  children: [
                    if (_connection.starting)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator(),
                      )
                    else if (server == null || !_connection.active)
                      Text(_transferred ? '账号信息已经传给新设备，首次绑定完成。'
                          : '开始连接后，这里将显示设备二维码。')
                    else ...[
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: QrImageView(
                          data: _qrData(server),
                          size: 250,
                          backgroundColor: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () => _copyPairingCode(server),
                          icon: const Icon(Icons.copy_rounded),
                          label: const Text('复制设备码'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _receiverConfirmed
                            ? '新设备已经确认，正在传输账号信息。可以离开本页，连接将继续。'
                            : '让未登录的新设备扫描此码，再扫描或粘贴新设备的回应码。连接期间可以离开本页。',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _AddDeviceCard(
                icon: Icons.verified_user_outlined,
                title: '第二步：确认新设备',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _receiverConfirmed
                          ? '已收到并确认这台新设备的回应。现在只需等待账号信息传输完成。'
                          : '新设备扫完上面的二维码后，会生成回应二维码/回应码。请在这里扫回来或粘贴回来。',
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed:
                          !_connection.active || server == null ||
                              _responseBusy ||
                              _transferred ||
                              _receiverConfirmed
                          ? null
                          : _scanResponseCode,
                      icon: _responseBusy
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              Platform.isWindows
                                  ? Icons.photo_library_outlined
                                  : Icons.qr_code_scanner_rounded,
                            ),
                      label: Text(
                        Platform.isWindows ? '选择新设备回应二维码图片' : '扫描新设备回应二维码',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _responseCodeController,
                      enabled:
                          _connection.active && server != null &&
                          !_responseBusy &&
                          !_transferred &&
                          !_receiverConfirmed,
                      minLines: 3,
                      maxLines: 6,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: '新设备回应码',
                        hintText: '也可以把新设备复制的回应码粘贴到这里',
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: '粘贴',
                          onPressed:
                              !_connection.active || server == null ||
                                  _responseBusy ||
                                  _transferred ||
                                  _receiverConfirmed
                              ? null
                              : () async {
                                  final data = await Clipboard.getData(
                                    'text/plain',
                                  );
                                  final value = data?.text?.trim();
                                  if (value == null || value.isEmpty) return;
                                  _responseCodeController.text = value;
                                },
                          icon: const Icon(Icons.content_paste_rounded),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed:
                          !_connection.active || server == null ||
                              _responseBusy ||
                              _transferred ||
                              _receiverConfirmed
                          ? null
                          : _acceptTypedResponse,
                      child: const Text('确认回应码'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (isBetaBuild) ...[
                OutlinedButton.icon(
                  onPressed: server == null && _connection.diagnostics == null ? null : _copyDiagnostics,
                  icon: const Icon(Icons.bug_report_outlined),
                  label: const Text('复制本次加入同步诊断'),
                ),
                const SizedBox(height: 12),
              ],
              _AddDeviceCard(
                icon: Icons.sync_alt_rounded,
                title: '已登录设备互相配对',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '只用于两台已经登录同一账号、但正式同步关系需要补配的情况。首次加入不需要走这里。',
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed: !pairingReady || _pairingBusy
                          ? null
                          : _scanPairingCode,
                      icon: _pairingBusy
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              Platform.isWindows
                                  ? Icons.photo_library_outlined
                                  : Icons.qr_code_scanner_rounded,
                            ),
                      label: Text(
                        Platform.isWindows ? '选择另一台设备二维码图片' : '扫描另一台已登录设备',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ScanDeviceCodePage extends StatefulWidget {
  const _ScanDeviceCodePage();

  @override
  State<_ScanDeviceCodePage> createState() => _ScanDeviceCodePageState();
}

class _ScanDeviceCodePageState extends State<_ScanDeviceCodePage> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
  );
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue?.trim();
      if (value == null || value.isEmpty) continue;
      _handled = true;
      Navigator.of(context).pop(value);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('扫描设备二维码')),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(controller: _controller, onDetect: _onDetect),
          Center(
            child: IgnorePointer(
              child: Container(
                width: 250,
                height: 250,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 3),
                  borderRadius: BorderRadius.circular(24),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddDeviceCard extends StatelessWidget {
  const _AddDeviceCard({
    required this.icon,
    required this.title,
    required this.child,
  });

  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(18),
      child: buildSectionCardContent(
        context,
        title: title,
        icon: icon,
        child: child,
      ),
    );
  }
}
