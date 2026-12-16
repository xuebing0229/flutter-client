import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../../core/theme/guild_layered_material.dart';
import '../../../core/user_error_message.dart';

import '../../../core/account/account_models.dart';
import '../../shared/presentation/spotlight_guide.dart';
import 'account_common_views.dart';
import 'account_avatar_editor.dart';

/// Native account management interaction flow, with platform operations
/// supplied by thin adapters.
class GuildAccountPage extends StatefulWidget {
  const GuildAccountPage({
    required this.changes, required this.accountState, required this.password,
    required this.avatarBytes, required this.devices, required this.currentDeviceId,
    required this.saveAvatar, required this.renameAccount,
    required this.changePassword, required this.renameDevice,
    required this.onRevokeDevice, required this.onBeforeSignOut,
    required this.returnToAccounts, this.forceFinalizeRevokedDevice,
    this.buildAddDevicePage, this.guideTargets, super.key,
  });

  final Listenable changes;
  final AccountSyncState? Function() accountState;
  final String? Function() password;
  final Uint8List? Function() avatarBytes;
  final List<AccountDevice> Function() devices;
  final String? Function() currentDeviceId;
  final Future<void> Function(List<int>) saveAvatar;
  final Future<void> Function(String) renameAccount;
  final Future<void> Function(String, String) changePassword;
  final Future<void> Function(String, String) renameDevice;
  final Future<void> Function(String) onRevokeDevice;
  final Future<void> Function() onBeforeSignOut;
  final Future<void> Function() returnToAccounts;
  final Future<void> Function(String)? forceFinalizeRevokedDevice;
  final WidgetBuilder? buildAddDevicePage;
  final QuickStartGuideTargets? guideTargets;

  @override
  State<GuildAccountPage> createState() => _GuildAccountPageState();
}

class _GuildAccountPageState extends State<GuildAccountPage> {
  bool _avatarBusy = false;

  Future<void> _pickAvatar() async {
    if (_avatarBusy) return;
    setState(() => _avatarBusy = true);
    try {
      await editAccountAvatar(context, save: widget.saveAvatar);
    } finally {
      if (mounted) setState(() => _avatarBusy = false);
    }
  }

  Future<void> _renameDevice(AccountDevice device, String name) async {
    try {
      await widget.renameDevice(device.id, name);
    } on FormatException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(userErrorMessage(error))),
      );
    }
  }

  Future<void> _revokeDevice(AccountDevice device) async {
    final canForce = widget.forceFinalizeRevokedDevice != null;
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => GuildAlertDialog(
        title: const Text('解绑这台设备？'),
        content: Text(
          canForce ? '“${device.name}”会从使用中设备移除。\n\n'
          '如果这台设备只是暂时离线，请选择“普通解绑”：'
          '它下次上线会收到解绑记录并退出账号，确认后才停止共享同步目录。\n\n'
          '如果这台设备上的 App 已经卸载、设备丢失或确定不会再打开旧安装，'
          '请选择“已卸载/丢失”：旧安装不可能再回传确认，会直接结束这条旧同步关系。'
          : '“${device.name}”会从使用中设备移除，并通过设备同步发送解绑状态。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('normal'),
            child: Text(canForce ? '普通解绑' : '解绑'),
          ),
          if (canForce) FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('force'),
            child: const Text('已卸载/丢失'),
          ),
        ],
      ),
    );
    if (action == null) return;

    try {
      await widget.onRevokeDevice(device.id);
      if (action == 'force') {
        await widget.forceFinalizeRevokedDevice?.call(device.id);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(userErrorMessage(error, action: '解绑设备失败'))),
      );
    }
  }

  Future<void> _signOut() async {
    await widget.onBeforeSignOut();
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    await widget.returnToAccounts();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.changes,
      builder: (context, _) => AccountManagementView(
        accountName: widget.accountState()?.accountName ?? '',
        password: widget.password(),
        avatarBytes: widget.avatarBytes(),
        onEditAvatar: _avatarBusy ? null : _pickAvatar,
        devices: widget.devices(),
        currentDeviceId: widget.currentDeviceId(),
        onRenameAccount: widget.renameAccount,
        onChangePassword: (currentPassword, newPassword) =>
            widget.changePassword(currentPassword, newPassword),
        onRenameDevice: _renameDevice,
        onRevokeDevice: _revokeDevice,
        onAddDevice: widget.buildAddDevicePage == null ? null : () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: widget.buildAddDevicePage!),
        ),
        onSignOut: _signOut,
        guideTargets: widget.guideTargets,
      ),
    );
  }
}
