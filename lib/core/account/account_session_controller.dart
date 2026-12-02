import 'dart:convert';

import 'account_local_state.dart';
import 'account_models.dart';
import 'account_session_logic.dart';
import 'account_state_mutations.dart';

class AccountSessionController {
  AccountSessionController({
    required this.accounts,
    required this.getSelectedAccountId,
    required this.setSelectedAccountId,
    required this.getStatus,
    required this.setStatus,
    required this.persist,
    required this.notify,
    required this.touchForLogin,
  });

  final Map<String, LocalAccountRecord> accounts;
  final String? Function() getSelectedAccountId;
  final void Function(String? value) setSelectedAccountId;
  final AccountStatus Function() getStatus;
  final void Function(AccountStatus value) setStatus;
  final Future<void> Function() persist;
  final void Function() notify;
  final Future<AccountSyncState> Function(LocalAccountRecord record)
      touchForLogin;

  LocalAccountRecord? get selectedRecord {
    final id = getSelectedAccountId();
    return id == null ? null : accounts[id];
  }

  /// Local activity is deliberately separate from remote snapshot merging.
  Future<void> touchCurrentDevice({
    required Future<AccountSyncState> Function(LocalAccountRecord) touch,
    bool unlockedOnly = false,
    bool notifyChange = true,
  }) async {
    final record = selectedRecord;
    if (record == null ||
        record.syncState.isRevoked(record.currentDeviceId) ||
        (unlockedOnly && getStatus() != AccountStatus.unlocked)) {
      return;
    }
    final touched = await touch(record);
    if (identical(touched, record.syncState)) return;
    accounts[record.syncState.accountId] = record.copyWith(syncState: touched);
    await persist();
    if (notifyChange) notify();
  }

  /// Native account merge sequence with an optional missing-device adapter.
  /// A remote snapshot is never treated as local activity. Web may skip
  /// unchanged snapshots to avoid echoing them back into its relay loop.
  Future<void> mergeSelectedAccountState(
    AccountSyncState incoming, {
    bool requireSelected = false,
    bool skipUnchanged = false,
    AccountSyncState Function(AccountSyncState, LocalAccountRecord)? restoreMissingDevice,
  }) async {
    final record = selectedRecord;
    if (record == null) {
      if (requireSelected) {
        throw const FormatException('备份账号与当前登录账号不一致。');
      }
      return;
    }
    if (record.syncState.accountId != incoming.accountId) {
      throw const FormatException('同步数据属于另一个账号，已拒绝合并。');
    }
    var merged = record.syncState.merge(incoming);
    if (restoreMissingDevice != null &&
        !merged.devices.containsKey(record.currentDeviceId) &&
        !merged.isRevoked(record.currentDeviceId)) {
      merged = restoreMissingDevice(merged, record);
    }
    final revoked = merged.isRevoked(record.currentDeviceId);
    final statusChanged = revoked && getStatus() != AccountStatus.revoked;
    if (skipUnchanged && !statusChanged &&
        jsonEncode(merged.toJson()) == jsonEncode(record.syncState.toJson())) {
      return;
    }
    accounts[record.syncState.accountId] = record.copyWith(syncState: merged);
    if (revoked) setStatus(AccountStatus.revoked);
    await persist();
    notify();
  }

  /// Native account adoption, with platform adapters for device identity
  /// and persistence. Remote revocations remain authoritative.
  Future<LocalAccountRecord> adoptAccount(
    AccountSyncState incoming, {
    required Future<({String deviceName, String platform,
      String? installationId, String? installationDeviceId,
      String? rememberedDeviceId})> Function(
        AccountSyncState merged, LocalAccountRecord? existing,
      ) resolveDevice,
    required String Function() newDeviceId,
    String? preferredDeviceId,
    bool select = true,
    bool stayLoggedIn = false,
  }) async {
    if (!incoming.hasCredentials) {
      throw const FormatException('同步账号缺少登录信息，不能加入。');
    }
    requireValidAccountId(incoming.accountId);
    final existing = accounts[incoming.accountId];
    final previousSelected = getSelectedAccountId();
    final previousStatus = getStatus();
    final merged = existing == null ? incoming : existing.syncState.merge(incoming);
    final LocalAccountRecord adopted;
    if (existing != null && isActiveLocalAccount(existing)) {
      // The native rejoin path retains the current device and its metadata.
      adopted = existing.copyWith(
        syncState: merged, stayLoggedIn: stayLoggedIn,
      );
    } else {
      final identity = await resolveDevice(merged, existing);
      final deviceId = selectAccountAdoptionDeviceId(
        state: merged,
        preferredDeviceId: preferredDeviceId,
        installationDeviceId: identity.installationDeviceId,
        rememberedDeviceId: identity.rememberedDeviceId,
        newDeviceId: newDeviceId,
      );
      adopted = LocalAccountRecord(
        syncState: touchAccountDeviceState(
          merged, deviceId: deviceId, createIfMissing: true,
          defaultName: identity.deviceName, platform: identity.platform,
          installationId: identity.installationId,
        ),
        currentDeviceId: deviceId,
        stayLoggedIn: stayLoggedIn,
      );
    }

    accounts[incoming.accountId] = adopted;
    if (select) {
      setSelectedAccountId(incoming.accountId);
      setStatus(accountStatusForRecord(adopted));
    } else if (getSelectedAccountId() == incoming.accountId) {
      setStatus(accountStatusForRecord(adopted));
    }
    try {
      await persist();
    } catch (_) {
      if (existing == null) {
        accounts.remove(incoming.accountId);
      } else {
        accounts[incoming.accountId] = existing;
      }
      setSelectedAccountId(previousSelected);
      setStatus(previousStatus);
      rethrow;
    }
    notify();
    return adopted;
  }

  /// Original native account removal sequence, with host-specific deletion
  /// and identity-marker handling supplied as an adapter.
  Future<void> removeLocalAccountById(
    String accountId, {
    required Future<void> Function(LocalAccountRecord) deleteLocalData,
  }) async {
    final id = requireValidAccountId(accountId);
    final record = accounts[id];
    if (record == null) return;
    await deleteLocalData(record);

    accounts.remove(id);
    if (getSelectedAccountId() == id) {
      setSelectedAccountId(null);
      setStatus(AccountStatus.unactivated);
    }
    await persist();
    notify();
  }

  Future<void> selectLocalAccount(String accountId) async {
    final record = accounts[accountId];
    if (record == null) {
      throw const FormatException('这个本机账号已经不存在。');
    }
    setSelectedAccountId(accountId);
    final locked = record.copyWith(stayLoggedIn: false);
    accounts[accountId] = locked;
    setStatus(accountStatusForRecord(locked));
    await persist();
    notify();
  }

  Future<bool> unlock({
    required String accountName,
    required String password,
  }) async {
    final record = selectedRecord;
    if (record == null || record.syncState.isRevoked(record.currentDeviceId)) {
      setStatus(accountStatusForRecord(record));
      notify();
      return false;
    }

    if (!accountCredentialsMatch(
      record: record,
      accountName: accountName,
      password: password,
    )) {
      return false;
    }

    final touched = await touchForLogin(record);
    accounts[record.syncState.accountId] = record.copyWith(
      syncState: touched,
      stayLoggedIn: true,
    );
    setStatus(AccountStatus.unlocked);
    await persist();
    notify();
    return true;
  }

  Future<void> lock() async {
    final record = selectedRecord;
    if (record == null) {
      setStatus(AccountStatus.unactivated);
      notify();
      return;
    }
    final locked = record.copyWith(stayLoggedIn: false);
    accounts[record.syncState.accountId] = locked;
    setStatus(accountStatusForRecord(locked));
    await persist();
    notify();
  }

  Future<void> returnToAccountChooser() async {
    final record = selectedRecord;
    if (record != null) {
      accounts[record.syncState.accountId] =
          record.copyWith(stayLoggedIn: false);
    }
    setSelectedAccountId(null);
    setStatus(AccountStatus.unactivated);
    await persist();
    notify();
  }

  Future<void> renameDevice(String deviceId, String name) async {
    final record = selectedRecord;
    if (record == null) return;
    accounts[record.syncState.accountId] = record.copyWith(
      syncState: renameAccountDeviceState(
        record.syncState,
        deviceId: deviceId,
        name: name,
      ),
    );
    await persist();
    notify();
  }

  Future<void> renameCurrentDevice(String name) {
    final id = selectedRecord?.currentDeviceId;
    if (id == null) return Future<void>.value();
    return renameDevice(id, name);
  }

  Future<void> renameAccount(String name) async {
    final record = selectedRecord;
    if (record == null) return;
    accounts[record.syncState.accountId] = record.copyWith(
      syncState: renameAccountState(record.syncState, name),
    );
    await persist();
    notify();
  }

  Future<void> setAccountAvatarBytes(List<int> bytes) async {
    if (bytes.isEmpty) {
      throw const FormatException('头像图片为空。');
    }
    if (bytes.length > 256 * 1024) {
      throw const FormatException('头像处理后仍超过 256 KB，请换一张图片。');
    }

    final record = selectedRecord;
    if (record == null || getStatus() != AccountStatus.unlocked) {
      throw const FormatException('当前账号未登录，不能修改头像。');
    }

    final now = DateTime.now().toUtc();
    accounts[record.syncState.accountId] = record.copyWith(
      syncState: record.syncState.copyWith(
        avatarBase64: base64Encode(bytes),
        avatarUpdatedAt: now,
      ),
    );

    await persist();
    notify();
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final record = selectedRecord;
    if (record == null || getStatus() != AccountStatus.unlocked) {
      throw const FormatException('当前账号未登录，不能修改密码。');
    }
    accounts[record.syncState.accountId] = record.copyWith(
      syncState: changeAccountPasswordState(
        record.syncState,
        currentPassword: currentPassword,
        newPassword: newPassword,
      ),
    );
    await persist();
    notify();
  }

  Future<void> revokeDevice(String deviceId) async {
    final record = selectedRecord;
    if (record == null) return;
    accounts[record.syncState.accountId] = record.copyWith(
      syncState: revokeAccountDeviceState(
        record.syncState,
        currentDeviceId: record.currentDeviceId,
        deviceId: deviceId,
      ),
    );
    await persist();
    notify();
  }
}

/// Identical public session operations for native and browser stores.
/// Storage and device identity remain the platform's responsibility.
mixin AccountSessionActions {
  AccountSessionController get sessionControllerForActions;

  Future<void> selectLocalAccount(String accountId) =>
      sessionControllerForActions.selectLocalAccount(accountId);

  Future<bool> unlock({
    required String accountName,
    required String password,
  }) =>
      sessionControllerForActions.unlock(
        accountName: accountName,
        password: password,
      );

  Future<void> renameDevice(String deviceId, String name) =>
      sessionControllerForActions.renameDevice(deviceId, name);

  Future<void> renameCurrentDevice(String name) =>
      sessionControllerForActions.renameCurrentDevice(name);

  Future<void> renameAccount(String name) =>
      sessionControllerForActions.renameAccount(name);

  Future<void> setAccountAvatarBytes(List<int> bytes) =>
      sessionControllerForActions.setAccountAvatarBytes(bytes);

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) =>
      sessionControllerForActions.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );

  Future<void> revokeDevice(String deviceId) =>
      sessionControllerForActions.revokeDevice(deviceId);

  Future<void> lock() => sessionControllerForActions.lock();

  Future<void> returnToAccountChooser() =>
      sessionControllerForActions.returnToAccountChooser();

}
