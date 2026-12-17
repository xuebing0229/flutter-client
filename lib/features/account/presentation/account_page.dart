import 'package:flutter/material.dart';

import '../../../core/account/account_store.dart';
import '../../../core/account/account_share_connection.dart';
import '../../../core/sync/sync_coordinator.dart';
import '../../shared/presentation/spotlight_guide.dart';
import 'guild_account_page.dart';
import 'share_account_device_page.dart';

class AccountPage extends StatelessWidget {
  const AccountPage({
    required this.store,
    required this.shareConnection,
    required this.syncCoordinator,
    required this.onBeforeSignOut,
    required this.onRevokeDevice,
    this.guideTargets,
    super.key,
  });

  final AccountStore store;
  final AccountShareConnection shareConnection;
  final SyncCoordinator syncCoordinator;
  final Future<void> Function() onBeforeSignOut;
  final Future<void> Function(String deviceId) onRevokeDevice;
  final QuickStartGuideTargets? guideTargets;

  @override
  Widget build(BuildContext context) => GuildAccountPage(
    changes: store,
    accountState: () => store.syncSnapshot,
    password: () => store.accountPassword,
    avatarBytes: () => store.accountAvatarBytes,
    devices: () => store.activeDevices,
    currentDeviceId: () => store.currentDeviceId,
    saveAvatar: store.setAccountAvatarBytes,
    renameAccount: store.renameAccount,
    changePassword: (oldPassword, newPassword) => store.changePassword(
      currentPassword: oldPassword, newPassword: newPassword),
    renameDevice: store.renameDevice,
    onRevokeDevice: onRevokeDevice,
    forceFinalizeRevokedDevice: syncCoordinator.forceFinalizeRevokedDevice,
    onBeforeSignOut: onBeforeSignOut,
    returnToAccounts: store.returnToAccountChooser,
    buildAddDevicePage: (_) => ShareAccountDevicePage(
      connection: shareConnection, syncCoordinator: syncCoordinator),
    guideTargets: guideTargets,
  );
}
