// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter

import 'dart:async';
import 'dart:html' as html;

import 'package:flutter/material.dart';
import '../../../core/user_error_message.dart';

import '../../../core/account/account_transfer_protocol.dart';
import '../../../core/account/account_join_connection.dart';
import '../../../core/account/account_package_adoption.dart';
import '../../../core/account/web_account_transfer_client.dart';
import '../../../core/account/web_account_store.dart';
import '../../../core/portability/web_backup_restore.dart';
import 'account_pairing_widgets.dart';

class WebExistingAccountJoinPage extends StatefulWidget {
  const WebExistingAccountJoinPage({
    required this.store,
    this.onImportBackup,
    super.key,
  });

  final WebAccountStore store;
  final Future<void> Function()? onImportBackup;

  @override
  State<WebExistingAccountJoinPage> createState() =>
      _WebExistingAccountJoinPageState();
}

class _WebExistingAccountJoinPageState
    extends State<WebExistingAccountJoinPage> {
  static const WebAccountTransferClient _client =
      WebAccountTransferClient();

  final TextEditingController _deviceCodeController =
      TextEditingController();

  AccountJoinConnection get _connection => widget.store.joinConnection;
  String? _error;
  bool _autoAttempted = false;

  @override
  void initState() {
    super.initState();
    _connection.addListener(_onConnectionChanged);
    _scheduleAutoFinish();
  }

  void _onConnectionChanged() {
    if (!mounted) return;
    setState(() {});
    _scheduleAutoFinish();
  }

  void _scheduleAutoFinish() {
    if (_autoAttempted || _connection.received == null || _connection.busy) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true ||
          _autoAttempted || _connection.received == null || _connection.busy) return;
      _autoAttempted = true;
      unawaited(_finishJoin());
    });
  }

  Future<void> _startJoin() async {
    if (_connection.busy || _connection.received != null) return;
    try {
      final raw = _deviceCodeController.text.trim();
      if (raw.isEmpty) throw const FormatException('请先粘贴原设备复制的设备码。');
      final descriptor = AccountTransferDescriptor.decode(AddDeviceCode.accountTransferFrom(raw));
      setState(() {
        _error = null;
        _autoAttempted = false;
      });
      unawaited(_connection.start((_) =>
        _client.start(descriptor, receiverName: _browserDeviceName())));
    } catch (error) {
      if (mounted) setState(() => _error = userErrorMessage(error, action: '网页设备加入失败'));
    }
  }

  Future<void> _finishJoin() async {
    if (!_connection.beginCommit()) return;
    var success = false;
    try {
      final backup = _connection.received!;
      final account = validateAccountPackage(backup);
      await ensureAccountPackageCanAdopt(
        hasActiveLocalAccount: widget.store.hasActiveLocalAccount(account.accountId),
        hasReadableWorkspace: () async => readWebWorkspaceBackup(account.accountId) != null,
      );
      final appDeviceId = backup.settings['joinDeviceId'];
      if (appDeviceId is! String || appDeviceId.length < 16) {
        throw const FormatException('网页设备身份无效，请重新加入。');
      }
      await commitWebAccountPackage(
        accountId: account.accountId, backup: backup,
        adoptAccount: () => widget.store.importAccountState(
          account, preferredDeviceId: appDeviceId,
          select: true, stayLoggedIn: false,
        ),
      );
      success = true;
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).popUntil((route) => route.isFirst);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('网页设备已加入账号，请输入账号密码登录。')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = userErrorMessage(error, action: '接收账号信息失败'));
    } finally {
      _connection.finishCommit(success: success);
    }
  }

  Future<void> _copyResponse() => copyPairingResponse(
    context,
    _connection.response,
    message: '回应码已复制，请粘贴回原设备确认',
  );


  String _browserDeviceName() {
    final ua = html.window.navigator.userAgent.toLowerCase();
    if (ua.contains('edg/')) return 'Edge 网页';
    if (ua.contains('firefox/')) return 'Firefox 网页';
    if (ua.contains('opr/') || ua.contains('opera')) return 'Opera 网页';
    if (ua.contains('chrome/') || ua.contains('crios/')) return 'Chrome 网页';
    if (ua.contains('safari/')) return 'Safari 网页';
    return '网页设备';
  }

  @override
  void dispose() {
    _deviceCodeController.dispose();
    _connection.removeListener(_onConnectionChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final response = _connection.response;

    return Scaffold(
      appBar: AppBar(title: const Text('从设备加入账号')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
            children: [
              Text(
                '在已经登录的手机或电脑打开「账号与设备 → 添加设备」，'
                '复制设备码并粘贴到这里。网页会生成回应二维码/回应码，'
                '让原设备确认一次即可加入。',
                style: TextStyle(
                  height: 1.5,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 18),
              GuildConnectionStatus(
                status: _connection.stopping ? '正在停止'
                    : _connection.committing ? '正在加入账号'
                    : _connection.received != null ? '连接完成 · 等待加入'
                    : _connection.starting ? '正在准备连接'
                    : _connection.active ? '连接中 · 等待原设备确认'
                    : '未连接',
                onStop: !_connection.stopping && !_connection.committing &&
                    (_connection.active || _connection.received != null)
                    ? () => unawaited(_connection.stop()) : null,
              ),
              if (!_connection.busy && _connection.received == null) ...[
                const SizedBox(height: 14),
                GuildPairingCodeCard(controller: _deviceCodeController,
                  busy: false, onJoin: _startJoin),
              ],
              if (_connection.received != null)
                FilledButton(
                  onPressed: _connection.busy ? null : _finishJoin,
                  child: const Text('确认加入'),
                ),
              if (response != null) ...[
                const SizedBox(height: 16),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      children: [
                        GuildPairingResponse(response: response, onCopy: _copyResponse),
                        const SizedBox(height: 12),
                        const LinearProgressIndicator(),
                        const SizedBox(height: 10),
                        Text(
                          '确认后会通过加密连接接收账号信息，可以离开本页。'
                          '随后登录账号，排单、成品和参考图会继续自动同步。',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (widget.onImportBackup != null) ...[
                const SizedBox(height: 16),
                GuildBackupJoinOption(
                  enabled: !_connection.busy && _connection.received == null,
                  onTap: () => widget.onImportBackup!.call(),
                ),
              ],
              if (_error != null || _connection.error != null) ...[
                const SizedBox(height: 16),
                GuildPairingError(message: _error ?? _connection.error!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
