import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'account_local_state.dart';
import 'account_join_connection.dart';
import 'account_models.dart';
import 'account_session_logic.dart';
import 'account_state_mutations.dart';

abstract class AccountSessionController extends ChangeNotifier {
  final AccountJoinConnection joinConnection = AccountJoinConnection();

  @override
  void dispose() {
    joinConnection.dispose();
    super.dispose();
  }

  @protected
  final accounts = <String, LocalAccountRecord>{};
  @protected
  String? selectedId;
  AccountStatus status = AccountStatus.loading;

  @protected
  Future<void> persistAccounts();
  @protected
  Future<AccountSyncState> touchForLogin(LocalAccountRecord record);

  @protected
  LocalAccountRecord? get selectedRecord => accounts[selectedId];

  String? get accountId => selectedId;
  String? get accountName => syncSnapshot?.accountName;
  String? get accountPassword => isUnlocked ? syncSnapshot?.password : null;
  Uint8List? get accountAvatarBytes =>
      decodeAccountAvatar(syncSnapshot?.avatarBase64);
  String? get currentDeviceId => selectedRecord?.currentDeviceId;
  AccountSyncState? get syncSnapshot => selectedRecord?.syncState;
  bool get isUnlocked => status == AccountStatus.unlocked;
  List<AccountDevice> get activeDevices =>
      sortedActiveAccountDevices(syncSnapshot);
  List<LocalAccountSummary> get localAccounts =>
      sortedLocalAccountSummaries(accounts);

  bool hasActiveLocalAccount(String accountId) =>
      isActiveLocalAccount(accounts[accountId]);

  /// Local activity is deliberately separate from remote snapshot merging.
  @protected
  @visibleForTesting
  Future<void> recordDeviceActivity({
    required Future<AccountSyncState> Function(LocalAccountRecord) touch,
    bool unlockedOnly = false,
    bool notifyChange = true,
  }) async {
    final record = selectedRecord;
    if (record == null ||
        record.syncState.isRevoked(record.currentDeviceId) ||
        (unlockedOnly && status != AccountStatus.unlocked)) {
      return;
    }
    final touched = await touch(record);
    // Device lookup can finish after logout, removal or a newer sync.
    if (!identical(selectedRecord, record) ||
        identical(touched, record.syncState)) {
      return;
    }
    accounts[record.syncState.accountId] = record.copyWith(syncState: touched);
    await persistAccounts();
    if (notifyChange) notifyListeners();
  }

  /// Native account merge sequence with an optional missing-device adapter.
  /// A remote snapshot is never treated as local activity. Web may skip
  /// unchanged snapshots to avoid echoing them back into its relay loop.
  @protected
  @visibleForTesting
  Future<void> mergeSelectedAccountState(
    AccountSyncState incoming, {
    bool requireSelected = false,
    bool skipUnchanged = false,
    AccountSyncState Function(AccountSyncState, LocalAccountRecord)?
    restoreMissingDevice,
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
    final statusChanged = revoked && status != AccountStatus.revoked;
    if (skipUnchanged &&
        !statusChanged &&
        jsonEncode(merged.toJson()) == jsonEncode(record.syncState.toJson())) {
      return;
    }
    accounts[record.syncState.accountId] = record.copyWith(syncState: merged);
    if (revoked) status = AccountStatus.revoked;
    await persistAccounts();
    notifyListeners();
  }

  /// Native account adoption, with platform adapters for device identity
  /// and persistence. Remote revocations remain authoritative.
  @protected
  @visibleForTesting
  Future<LocalAccountRecord> adoptAccount(
    AccountSyncState incoming, {
    required Future<
      ({
        String deviceName,
        String platform,
        String? installationId,
        String? installationDeviceId,
        String? rememberedDeviceId,
      })
    >
    Function(AccountSyncState merged, LocalAccountRecord? existing)
    resolveDevice,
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
    final previousSelected = selectedId;
    final previousStatus = status;
    final previousRecord = selectedRecord;
    final merged = existing == null
        ? incoming
        : existing.syncState.merge(incoming);
    final LocalAccountRecord adopted;
    if (existing != null && isActiveLocalAccount(existing)) {
      // The native rejoin path retains the current device and its metadata.
      adopted = existing.copyWith(
        syncState: merged,
        stayLoggedIn: stayLoggedIn,
      );
    } else {
      final identity = await resolveDevice(merged, existing);
      if (!identical(accounts[incoming.accountId], existing) ||
          selectedId != previousSelected ||
          status != previousStatus ||
          !identical(selectedRecord, previousRecord)) {
        throw const FormatException('账号状态已变化，请重新加入。');
      }
      final deviceId = selectAccountAdoptionDeviceId(
        state: merged,
        preferredDeviceId: preferredDeviceId,
        installationDeviceId: identity.installationDeviceId,
        rememberedDeviceId: identity.rememberedDeviceId,
        newDeviceId: newDeviceId,
      );
      adopted = LocalAccountRecord(
        syncState: touchAccountDeviceState(
          merged,
          deviceId: deviceId,
          createIfMissing: true,
          defaultName: identity.deviceName,
          platform: identity.platform,
          installationId: identity.installationId,
        ),
        currentDeviceId: deviceId,
        stayLoggedIn: stayLoggedIn,
      );
    }

    accounts[incoming.accountId] = adopted;
    if (select) selectedId = incoming.accountId;
    if (selectedId == incoming.accountId) {
      status = accountStatusForRecord(adopted);
    }
    final adoptedSelection = selectedId;
    final adoptedStatus = status;
    try {
      await persistAccounts();
    } catch (_) {
      // Roll back only our own write, never a later logout, merge or removal.
      if (identical(accounts[incoming.accountId], adopted)) {
        final restoreSelection =
            selectedId == adoptedSelection && status == adoptedStatus &&
            (adoptedSelection == incoming.accountId ||
                identical(selectedRecord, previousRecord));
        if (existing == null) {
          accounts.remove(incoming.accountId);
        } else {
          accounts[incoming.accountId] = existing;
        }
        if (restoreSelection) {
          selectedId = previousSelected;
          status = identical(selectedRecord, previousRecord)
              ? previousStatus
              : accountStatusForRecord(selectedRecord);
        }
        notifyListeners();
      }
      rethrow;
    }
    notifyListeners();
    return adopted;
  }

  /// Original native account removal sequence, with host-specific deletion
  /// and identity-marker handling supplied as an adapter.
  @protected
  @visibleForTesting
  Future<void> removeAccountRecord(
    String accountId, {
    required Future<void> Function(LocalAccountRecord) deleteLocalData,
  }) async {
    final id = requireValidAccountId(accountId);
    final record = accounts[id];
    if (record == null) return;
    await deleteLocalData(record);

    accounts.remove(id);
    if (selectedId == id) {
      selectedId = null;
      status = AccountStatus.unactivated;
    }
    await persistAccounts();
    notifyListeners();
  }

  Future<void> selectLocalAccount(String accountId) async {
    final record = accounts[accountId];
    if (record == null) {
      throw const FormatException('这个本机账号已经不存在。');
    }
    selectedId = accountId;
    final locked = record.copyWith(stayLoggedIn: false);
    accounts[accountId] = locked;
    status = accountStatusForRecord(locked);
    await persistAccounts();
    notifyListeners();
  }

  Future<bool> unlock({
    required String accountName,
    required String password,
  }) async {
    final record = selectedRecord;
    if (record == null || record.syncState.isRevoked(record.currentDeviceId)) {
      status = accountStatusForRecord(record);
      notifyListeners();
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
    // Only unlock the exact record whose credentials were checked.
    if (!identical(selectedRecord, record)) return false;
    final id = record.syncState.accountId;
    final unlocked = record.copyWith(syncState: touched, stayLoggedIn: true);
    accounts[id] = unlocked;
    try {
      await persistAccounts();
    } catch (_) {
      // A later logout, removal or revocation must survive a failed write.
      if (identical(accounts[id], unlocked)) accounts[id] = record;
      rethrow;
    }
    if (selectedId != id) return false;
    status = accountStatusForRecord(selectedRecord);
    notifyListeners();
    return isUnlocked;
  }

  Future<void> lock() async {
    final record = selectedRecord;
    if (record == null) {
      status = AccountStatus.unactivated;
      notifyListeners();
      return;
    }
    final locked = record.copyWith(stayLoggedIn: false);
    accounts[record.syncState.accountId] = locked;
    status = accountStatusForRecord(locked);
    await persistAccounts();
    notifyListeners();
  }

  Future<void> returnToAccountChooser() async {
    final record = selectedRecord;
    if (record != null) {
      accounts[record.syncState.accountId] = record.copyWith(
        stayLoggedIn: false,
      );
    }
    selectedId = null;
    status = AccountStatus.unactivated;
    await persistAccounts();
    notifyListeners();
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
    await persistAccounts();
    notifyListeners();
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
    await persistAccounts();
    notifyListeners();
  }

  Future<void> setAccountAvatarBytes(List<int> bytes) async {
    if (bytes.isEmpty) {
      throw const FormatException('头像图片为空。');
    }
    if (bytes.length > 256 * 1024) {
      throw const FormatException('头像处理后仍超过 256 KB，请换一张图片。');
    }

    final record = selectedRecord;
    if (record == null || status != AccountStatus.unlocked) {
      throw const FormatException('当前账号未登录，不能修改头像。');
    }

    final now = DateTime.now().toUtc();
    accounts[record.syncState.accountId] = record.copyWith(
      syncState: record.syncState.copyWith(
        avatarBase64: base64Encode(bytes),
        avatarUpdatedAt: now,
      ),
    );

    await persistAccounts();
    notifyListeners();
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final record = selectedRecord;
    if (record == null || status != AccountStatus.unlocked) {
      throw const FormatException('当前账号未登录，不能修改密码。');
    }
    accounts[record.syncState.accountId] = record.copyWith(
      syncState: changeAccountPasswordState(
        record.syncState,
        currentPassword: currentPassword,
        newPassword: newPassword,
      ),
    );
    await persistAccounts();
    notifyListeners();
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
    await persistAccounts();
    notifyListeners();
  }
}
