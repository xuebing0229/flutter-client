import 'dart:convert';
import 'dart:math';

import 'account_models.dart';
import 'account_local_state.dart';

export 'account_local_state.dart' show AccountStatus, LocalAccountSummary;
import 'account_activation_flow.dart';
import 'activation_api.dart';
import 'account_session_logic.dart';
import 'account_session_controller.dart';
import 'device_descriptor.dart';
import 'offline_license.dart';
import '../web/web_platform_bridge.dart';

class WebAccountStore extends AccountSessionController {
  WebAccountStore({
    OfflineLicenseVerifier verifier = const OfflineLicenseVerifier(),
    ActivationApiClient activationApi = const ActivationApiClient(),
  })  : _verifier = verifier,
        _activationApi = activationApi;

  static const String _storageKey = 'adventurers-guild.web.accounts.v1';

  final OfflineLicenseVerifier _verifier;
  final ActivationApiClient _activationApi;
  final Random _random = Random.secure();
  String _deviceName = '网页设备';

  Future<void> load() async {
    _deviceName = (await DeviceDescriptor.current()).name;
    try {
      final source = webStorageGet(_storageKey);
      if (source == null || source.trim().isEmpty) {
        status = AccountStatus.unactivated;
        notifyListeners();
        return;
      }

      final decoded = jsonDecode(source);
      if (decoded is! Map || decoded['schemaVersion'] != 1) {
        throw const FormatException('网页账号数据版本无效。');
      }

      accounts.clear();
      final rawAccounts = decoded['accounts'];
      if (rawAccounts is! List) {
        throw const FormatException('网页账号列表格式无效。');
      }
      for (final item in rawAccounts) {
        if (item is! Map) {
          throw const FormatException('网页账号记录格式无效。');
        }
        final record = LocalAccountRecord.fromJson(
          item.map((key, value) => MapEntry(key.toString(), value)),
        );
        accounts[record.syncState.accountId] = record;
        _rememberDeviceId(
          record.syncState.accountId,
          record.currentDeviceId,
        );
      }

      final selected = decoded['selectedAccountId'];
      if (selected != null && selected is! String) {
        throw const FormatException('网页当前账号格式无效。');
      }
      selectedId = selected as String?;
      if (selectedId != null &&
          !accounts.containsKey(selectedId)) {
        selectedId = null;
      }
      _restoreStatus();
    } catch (_) {
      accounts.clear();
      selectedId = null;
      status = AccountStatus.unactivated;
    }
    notifyListeners();
  }

  void _restoreStatus() {
    status = accountStatusForRecord(selectedRecord);
  }

  Future<void> activate({
    required String activationCode,
    required String accountName,
    required String password,
  }) async {
    final license = await verifyAndRedeemAccountActivation(
      activationCode: activationCode,
      accountName: accountName,
      password: password,
      verifier: _verifier,
      activationApi: _activationApi,
      hasLocalAccount: accounts.containsKey,
      claimFor: _activationClaimFor,
      clearClaim: _clearActivationClaim,
    );

    await completeLocalAccountActivation(
      license: license,
      accountName: accountName,
      password: password,
      createDevice: () async {
        final deviceId = _randomDeviceId();
        _rememberDeviceId(license.accountId, deviceId);
        return ActivatedDeviceIdentity(
          id: deviceId, name: _deviceName, platform: 'web',
        );
      },
      accounts: accounts,
      selectAccount: (id) => selectedId = id,
      setStatus: (value) => status = value,
      persist: persistAccounts,
      clearClaim: _clearActivationClaim,
      notify: notifyListeners,
    );
  }

  Future<void> importAccountState(
    AccountSyncState incoming, {
    bool select = true,
    bool stayLoggedIn = false,
    String? preferredDeviceId,
  }) async {
    final adopted = await adoptAccount(
      incoming,
      preferredDeviceId: preferredDeviceId,
      newDeviceId: _randomDeviceId,
      select: select,
      stayLoggedIn: stayLoggedIn,
      resolveDevice: (merged, existing) async => (
        deviceName: _deviceName, platform: 'web',
        installationId: null, installationDeviceId: null,
        rememberedDeviceId: existing == null
            ? _rememberedDeviceIdForAccount(merged.accountId) : null,
      ),
    );
    _rememberDeviceId(incoming.accountId, adopted.currentDeviceId);
  }

  Future<void> mergeCurrentAccountState(AccountSyncState incoming) =>
      mergeSelectedAccountState(
        incoming,
        requireSelected: true,
        skipUnchanged: true,
        restoreMissingDevice: (state, record) => touchAccountDeviceState(
          state,
          deviceId: record.currentDeviceId,
          createIfMissing: true,
          defaultName: _deviceName,
          platform: 'web',
        ),
      );

  AccountSyncState _touchWebDevice(
    LocalAccountRecord record, {
    required bool createIfMissing,
  }) {
    final touched = touchAccountDeviceState(
      record.syncState,
      deviceId: record.currentDeviceId,
      createIfMissing: createIfMissing,
      defaultName: _deviceName,
      platform: 'web',
    );
    return upgradeDefaultWebDeviceName(
      touched,
      deviceId: record.currentDeviceId,
      browserName: _deviceName,
    );
  }

  @override
  Future<AccountSyncState> touchForLogin(LocalAccountRecord record) async =>
      _touchWebDevice(record, createIfMissing: false);

  /// Local session activity only; never touch timestamps during remote merges.
  Future<void> touchCurrentDevice() =>
      recordDeviceActivity(
        unlockedOnly: true,
        touch: (record) async => _touchWebDevice(record, createIfMissing: true),
      );

  Future<void> removeSelectedLocalAccount() async {
    final id = selectedId;
    if (id == null) return;
    await removeLocalAccountById(id);
  }

  Future<void> removeLocalAccountById(String accountId) =>
      removeAccountRecord(
        accountId,
        deleteLocalData: (record) async {
          final id = record.syncState.accountId;
          _rememberDeviceId(id, record.currentDeviceId);
          try {
            webStorageRemove('adventurers-guild.web.workspace.v2.$id');
          } catch (_) {}
        },
      );

  Future<String> _activationClaimFor(ActivationLicense license) {
    final key =
        'adventurers-guild.web.activation-claim.v1.${license.accountId}';
    return recoverOrCreateActivationClaim(
      license: license,
      read: () async => webStorageGet(key),
      write: (source) async { webStorageSet(key, source); },
      newClaimId: () =>
          'claim-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-'
          '${_random.nextInt(0x7fffffff).toRadixString(36)}',
    );
  }

  Future<void> _clearActivationClaim(String accountId) async {
    try {
      webStorageRemove(
        'adventurers-guild.web.activation-claim.v1.$accountId',
      );
    } catch (_) {}
  }

  String? _rememberedDeviceIdForAccount(String accountId) {
    final key = 'adventurers-guild.web.device.v1.$accountId';
    try {
      final existing = webStorageGet(key);
      if (existing != null && existing.trim().isNotEmpty) {
        return existing.trim();
      }
    } catch (_) {}
    return null;
  }

  void _rememberDeviceId(String accountId, String deviceId) {
    try {
      webStorageSet(
        'adventurers-guild.web.device.v1.$accountId',
        deviceId,
      );
    } catch (_) {}
  }

  String _randomDeviceId() {
    return 'web-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-'
        '${_random.nextInt(0x7fffffff).toRadixString(36)}';
  }

  @override
  Future<void> persistAccounts() async {
    final payload = <String, dynamic>{
      'schemaVersion': 1,
      'selectedAccountId': selectedId,
      'accounts': <Map<String, dynamic>>[
        for (final record in accounts.values) record.toJson(),
      ],
    };
    webStorageSet(_storageKey, jsonEncode(payload));
  }
}
