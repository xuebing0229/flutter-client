import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'account_models.dart';
import 'account_local_state.dart';

export 'account_local_state.dart' show AccountStatus, LocalAccountSummary;
import 'account_activation_flow.dart';
import 'account_session_logic.dart';
import 'account_session_controller.dart';
import 'activation_api.dart';
import 'device_descriptor.dart';
import 'offline_license.dart';
import '../storage/atomic_file.dart';

class LocalDeviceRemovalSnapshot {
  const LocalDeviceRemovalSnapshot({
    required this.state,
    required this.deviceId,
  });

  final AccountSyncState state;
  final String deviceId;
}

class AccountStore extends AccountSessionController {
  AccountStore({
    OfflineLicenseVerifier verifier = const OfflineLicenseVerifier(),
    ActivationApiClient activationApi = const ActivationApiClient(),
  })  : _verifier = verifier,
        _activationApi = activationApi;

  static const String _fileName = 'account-state-v1.json';
  static const String _accountsDirName = 'accounts';
  static const String _deviceIdentityFileName = 'local-device-id.txt';
  static const String _installationIdentityFileName = 'installation-id-v1.txt';
  static const String _pendingActivationDirName = 'pending-activations';

  final OfflineLicenseVerifier _verifier;
  final ActivationApiClient _activationApi;
  Future<void> _saveTail = Future<void>.value();

  String? get activationSerial => selectedRecord?.activationSerial;
  bool get isActivated => syncSnapshot?.hasCredentials == true;

  LocalDeviceRemovalSnapshot? localDeviceRemovalSnapshot(
    String accountId,
  ) {
    final id = requireValidAccountId(accountId);
    final record = accounts[id];
    if (record == null) return null;
    return LocalDeviceRemovalSnapshot(
      state: record.syncState,
      deviceId: record.currentDeviceId,
    );
  }

  List<String> get revokedLocalAccountIds => <String>[
    for (final entry in accounts.entries)
      if (entry.value.syncState.isRevoked(entry.value.currentDeviceId))
        entry.key,
  ];

  int get revokedDeviceCount => syncSnapshot?.revocations.length ?? 0;

  Future<File> _file() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}/$_fileName');
  }

  Future<File> _installationIdentityFile() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}/$_installationIdentityFileName');
  }

  Future<String> _installationIdentity() async {
    final file = await _installationIdentityFile();
    try {
      if (await file.exists()) {
        final value = (await file.readAsString()).trim();
        if (value.length >= 16) return value;
      }
    } catch (_) {
      // Replace a damaged marker below.
    }

    final value = _randomId();
    await file.parent.create(recursive: true);
    await atomicWriteString(file, value);
    return value;
  }

  Future<File> _deviceIdentityFile(String accountId) async {
    final directory = await getApplicationSupportDirectory();
    final safeAccountId = requireValidAccountId(accountId);
    return File(
      '${directory.path}/$_accountsDirName/'
      '$safeAccountId/$_deviceIdentityFileName',
    );
  }

  Future<File> _pendingActivationFile(String accountId) async {
    final directory = await getApplicationSupportDirectory();
    final safeAccountId = requireValidAccountId(accountId);
    return File(
      '${directory.path}/$_pendingActivationDirName/$safeAccountId.json',
    );
  }

  Future<String> _activationClaimFor(ActivationLicense license) async {
    final file = await _pendingActivationFile(license.accountId);
    return recoverOrCreateActivationClaim(
      license: license,
      read: () async => await file.exists() ? await file.readAsString() : null,
      write: (source) async {
        await file.parent.create(recursive: true);
        await atomicWriteString(file, source);
      },
      newClaimId: _randomId,
    );
  }

  Future<void> _clearActivationClaim(String accountId) async {
    try {
      final file = await _pendingActivationFile(accountId);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // The account is already safely local; stale retry metadata is harmless.
    }
  }

  Future<String?> _readDeviceIdentity(AccountSyncState state) async {
    try {
      final file = await _deviceIdentityFile(state.accountId);
      if (!await file.exists()) return null;
      final deviceId = (await file.readAsString()).trim();
      if (deviceId.isEmpty || !state.devices.containsKey(deviceId)) {
        return null;
      }
      return deviceId;
    } catch (_) {
      return null;
    }
  }

  Future<void> load({
    Future<List<AccountSyncState>> Function()? recoveryLoader,
  }) async {
    var needsRecovery = false;

    try {
      final file = await _file();
      if (!await file.exists()) {
        needsRecovery = true;
      } else {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is! Map) {
          throw const FormatException('账号数据格式无效。');
        }
        final json = decoded.map(
          (key, value) => MapEntry(key.toString(), value),
        );
        final schemaVersion = json['schemaVersion'];
        if (schemaVersion is! int || schemaVersion < 1 || schemaVersion > 4) {
          throw const FormatException('本机账号数据版本不匹配。');
        }

        accounts.clear();

        final rawAccounts = json['accounts'];
        final migrated = schemaVersion != 4;
        if (rawAccounts is List) {
          for (final item in rawAccounts) {
            if (item is! Map) {
              throw const FormatException('本机账号记录格式无效。');
            }
            final map = item.map(
              (key, value) => MapEntry(key.toString(), value),
            );
            final record = LocalAccountRecord.fromJson(
              map,
              allowMissingPassword: schemaVersion < 4,
            );
            final accountId = record.syncState.accountId;
            if (accounts.containsKey(accountId)) {
              throw const FormatException('本机账号数据包含重复账号。');
            }
            accounts[accountId] = record;
          }
        } else if (schemaVersion < 4) {
          final rawSync = json['syncState'];
          final legacyDeviceId = json['currentDeviceId'];
          if (rawSync is! Map ||
              legacyDeviceId is! String ||
              legacyDeviceId.isEmpty) {
            throw const FormatException('旧版本机账号数据格式无效。');
          }
          var syncState = AccountSyncState.fromCompatibleJson(
            rawSync.map((key, value) => MapEntry(key.toString(), value)),
            allowMissingPassword: true,
          );
          if (!syncState.devices.containsKey(legacyDeviceId)) {
            final now = DateTime.now().toUtc();
            syncState = syncState.copyWith(
              devices: <String, AccountDevice>{
                ...syncState.devices,
                legacyDeviceId: AccountDevice(
                  id: legacyDeviceId,
                  name: '当前设备',
                  platform: 'unknown',
                  firstSeenAt: now,
                  lastSeenAt: now,
                ),
              },
            );
          }
          accounts[syncState.accountId] = LocalAccountRecord(
            syncState: syncState,
            currentDeviceId: legacyDeviceId,
            activationSerial: json['activationSerial'] as String?,
            stayLoggedIn: json['stayLoggedIn'] as bool? ?? true,
          );
          selectedId = syncState.accountId;
        } else {
          throw const FormatException('账号数据不是当前多账号格式。');
        }
        final selectedAccountId = json['selectedAccountId'];
        if (selectedAccountId != null && selectedAccountId is! String) {
          throw const FormatException('本机账号选择状态格式无效。');
        }
        if (rawAccounts is List) {
          selectedId = selectedAccountId as String?;
        }

        if (selectedId != null &&
            !accounts.containsKey(selectedId)) {
          throw const FormatException('本机当前账号不存在。');
        }

        // Any account that already exists locally has completed activation.
        // Remove stale retry claims left behind by an interrupted cleanup so
        // they cannot later be reused after the local account is removed.
        for (final accountId in accounts.keys) {
          await _clearActivationClaim(accountId);
        }

        await _restoreSelectedStatus();
        if (migrated &&
            accounts.values.every(
              (record) => record.syncState.hasCredentials,
            )) {
          await persistAccounts();
        }
        notifyListeners();
        return;
      }
    } catch (_) {
      accounts.clear();
      selectedId = null;
      needsRecovery = true;
    }

    if (needsRecovery && recoveryLoader != null) {
      try {
        final recovered = await recoveryLoader();
        if (await _recoverLocalAccounts(recovered)) {
          notifyListeners();
          return;
        }
      } catch (_) {
        // If recovery data is unavailable, fall back to the normal entry page.
      }
    }

    status = AccountStatus.unactivated;
    notifyListeners();
  }

  Future<bool> _recoverLocalAccounts(List<AccountSyncState> recovered) async {
    final unique = <String, AccountSyncState>{};
    for (final state in recovered) {
      if (state.accountId.isEmpty || !state.hasCredentials) continue;
      unique.putIfAbsent(state.accountId, () => state);
    }
    if (unique.isEmpty) return false;

    accounts.clear();
    selectedId = null;

    for (final state in unique.values) {
      final currentDeviceId = await _readDeviceIdentity(state);
      if (currentDeviceId == null) {
        // Never mint a fresh trusted device identity during passive recovery.
        // Without the local marker, the account must be joined explicitly.
        continue;
      }

      accounts[state.accountId] = LocalAccountRecord(
        syncState: state,
        currentDeviceId: currentDeviceId,
        activationSerial: null,
        stayLoggedIn: false,
      );
    }

    if (accounts.isEmpty) return false;

    if (accounts.length == 1) {
      selectedId = accounts.keys.single;
      final record = selectedRecord!;
      status = record.syncState.isRevoked(record.currentDeviceId)
          ? AccountStatus.revoked
          : AccountStatus.locked;
    } else {
      status = AccountStatus.unactivated;
    }

    await persistAccounts();
    return true;
  }

  Future<void> _restoreSelectedStatus() async {
    status = accountStatusForRecord(selectedRecord);
    if (status == AccountStatus.unlocked) {
      await touchCurrentDevice(notify: false);
    }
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
        final descriptor = await DeviceDescriptor.current();
        final installationId = await _installationIdentity();
        return ActivatedDeviceIdentity(
          id: _randomId(), name: descriptor.name,
          platform: descriptor.platform, installationId: installationId,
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

  @override
  Future<AccountSyncState> touchForLogin(LocalAccountRecord record) async {
    final installationId = await _installationIdentity();
    return touchAccountDeviceState(
      record.syncState,
      deviceId: record.currentDeviceId,
      createIfMissing: false,
      installationId: installationId,
    );
  }

  Future<void> touchCurrentDevice({bool notify = true}) =>
      recordDeviceActivity(notifyChange: notify, touch: touchForLogin);

  void validateSyncTransportBinding({
    required String appDeviceId,
    required String syncTransportId,
  }) {
    final normalizedAppDeviceId = appDeviceId.trim();
    final normalizedTransportId = syncTransportId.trim();
    if (normalizedAppDeviceId.isEmpty) {
      throw const FormatException('同步设备身份缺失。');
    }
    if (normalizedTransportId.length < 20) {
      throw const FormatException('同步设备 ID 格式无效。');
    }

    final record = selectedRecord;
    if (record == null) return;

    if (record.syncState.isRevoked(normalizedAppDeviceId)) {
      throw const FormatException('这台设备已经解绑，不能重新加入同步。');
    }

    final current = record.syncState.devices[normalizedAppDeviceId];
    if (current?.syncTransportId != null &&
        current!.syncTransportId != normalizedTransportId) {
      throw const FormatException('这台设备的同步身份与已记录身份不一致。');
    }

    for (final device in record.syncState.devices.values) {
      if (device.id == normalizedAppDeviceId) continue;
      if (device.syncTransportId == normalizedTransportId &&
          !record.syncState.isRevoked(device.id)) {
        throw const FormatException('这个同步身份已经绑定到另一台使用中设备。');
      }
    }
  }

  Future<String?> reconcileCurrentDeviceTransportIdentity({
    required String syncTransportId,
  }) async {
    final normalizedTransportId = syncTransportId.trim();
    if (normalizedTransportId.length < 20) {
      throw const FormatException('同步设备 ID 格式无效。');
    }

    final record = selectedRecord;
    if (record == null) return null;
    final currentId = record.currentDeviceId;
    if (record.syncState.isRevoked(currentId)) return currentId;

    final current = record.syncState.devices[currentId];
    if (current == null) return currentId;

    final installationId = await _installationIdentity();
    final aliases = <AccountDevice>[current];

    for (final device in record.syncState.activeDevices) {
      if (device.id == currentId) continue;

      // Never infer physical identity from display name/platform. Two genuine
      // devices can have the same Windows/Android name, and treating that as a
      // duplicate revokes a freshly joined device before its account state can
      // reach the existing peers. Exact stable-installation or transport
      // identity is required for automatic collapse.
      if (isSameDeviceIdentityForAutomaticDedupe(
        installationId: installationId,
        syncTransportId: normalizedTransportId,
        candidate: device,
      )) {
        aliases.add(device);
      }
    }

    if (aliases.length == 1) {
      // Reading transport status is not a user activity or account change.
      if (current.installationId == installationId &&
          current.syncTransportId == normalizedTransportId) {
        return currentId;
      }
      final devices = <String, AccountDevice>{...record.syncState.devices};
      devices[currentId] = current.copyWith(
        installationId: installationId,
        syncTransportId: normalizedTransportId,
        lastSeenAt: DateTime.now().toUtc(),
      );
      accounts[record.syncState.accountId] = record.copyWith(
        syncState: record.syncState.copyWith(devices: devices),
      );
      await persistAccounts();
      return currentId;
    }

    aliases.sort((left, right) {
      final byFirstSeen = left.firstSeenAt.compareTo(right.firstSeenAt);
      if (byFirstSeen != 0) return byFirstSeen;
      return left.id.compareTo(right.id);
    });
    final canonical = aliases.first;
    final now = DateTime.now().toUtc();

    final devices = <String, AccountDevice>{...record.syncState.devices};
    devices[canonical.id] = canonical.copyWith(
      name: current.name,
      platform: current.platform,
      lastSeenAt: now,
      syncTransportId: normalizedTransportId,
      installationId: installationId,
    );

    final revocations = <String, DeviceRevocation>{
      ...record.syncState.revocations,
    };
    for (final duplicate in aliases) {
      if (duplicate.id == canonical.id) continue;
      revocations.putIfAbsent(
        duplicate.id,
        () => DeviceRevocation(deviceId: duplicate.id, revokedAt: now),
      );
    }

    accounts[record.syncState.accountId] = record.copyWith(
      currentDeviceId: canonical.id,
      syncState: record.syncState.copyWith(
        devices: devices,
        revocations: revocations,
      ),
    );

    await persistAccounts();
    notifyListeners();
    return canonical.id;
  }

  Future<void> bindSyncTransportId({
    required String appDeviceId,
    required String syncTransportId,
    required String name,
    required String platform,
  }) async {
    final normalizedAppDeviceId = appDeviceId.trim();
    final normalizedTransportId = syncTransportId.trim();
    final normalizedName = name.trim();
    final normalizedPlatform = platform.trim();
    if (normalizedName.isEmpty || normalizedPlatform.isEmpty) {
      throw const FormatException('同步设备信息不完整。');
    }
    validateSyncTransportBinding(
      appDeviceId: normalizedAppDeviceId,
      syncTransportId: normalizedTransportId,
    );

    final record = selectedRecord;
    if (record == null) return;

    final now = DateTime.now().toUtc();
    final installationId = normalizedAppDeviceId == record.currentDeviceId
        ? await _installationIdentity()
        : null;
    final devices = <String, AccountDevice>{...record.syncState.devices};
    final current = devices[normalizedAppDeviceId];

    if (current != null && current.syncTransportId == normalizedTransportId) {
      return;
    }

    devices[normalizedAppDeviceId] = current == null
        ? AccountDevice(
            id: normalizedAppDeviceId,
            name: normalizedName,
            platform: normalizedPlatform,
            firstSeenAt: now,
            lastSeenAt: now,
            syncTransportId: normalizedTransportId,
            installationId: installationId,
          )
        : current.copyWith(
            syncTransportId: normalizedTransportId,
            installationId: installationId,
            lastSeenAt: now,
          );

    accounts[record.syncState.accountId] = record.copyWith(
      syncState: record.syncState.copyWith(devices: devices),
    );

    await persistAccounts();
    notifyListeners();
  }

  Future<void> registerRelayOnlyDevice({
    required String appDeviceId,
    required String name,
    required String platform,
  }) async {
    final normalizedAppDeviceId = appDeviceId.trim();
    final normalizedName = name.trim();
    final normalizedPlatform = platform.trim();
    if (normalizedAppDeviceId.length < 16 ||
        normalizedName.isEmpty ||
        normalizedPlatform.isEmpty) {
      throw const FormatException('网页设备信息不完整。');
    }

    final record = selectedRecord;
    if (record == null) return;

    final now = DateTime.now().toUtc();
    final devices = <String, AccountDevice>{...record.syncState.devices};
    final current = devices[normalizedAppDeviceId];
    devices[normalizedAppDeviceId] = current == null
        ? AccountDevice(
            id: normalizedAppDeviceId,
            name: normalizedName,
            platform: normalizedPlatform,
            firstSeenAt: now,
            lastSeenAt: now,
          )
        : current.copyWith(
            name: normalizedName,
            platform: normalizedPlatform,
            lastSeenAt: now,
          );

    accounts[record.syncState.accountId] = record.copyWith(
      syncState: record.syncState.copyWith(devices: devices),
    );
    await persistAccounts();
    notifyListeners();
  }

  Future<void> adoptSyncedAccount(
    AccountSyncState incoming, {
    String? preferredDeviceId,
  }) async {
    await adoptAccount(
      incoming,
      preferredDeviceId: preferredDeviceId,
      newDeviceId: _randomId,
      resolveDevice: (merged, existing) async {
        final descriptor = await DeviceDescriptor.current();
        final installationId = await _installationIdentity();
        final rememberedDeviceId =
            existing == null ? await _readDeviceIdentity(merged) : null;
        String? installationDeviceId;
        for (final device in merged.activeDevices) {
          if (device.installationId?.trim() == installationId) {
            installationDeviceId = device.id;
            break;
          }
        }
        return (
          deviceName: descriptor.name, platform: descriptor.platform,
          installationId: installationId,
          installationDeviceId: installationDeviceId,
          rememberedDeviceId: rememberedDeviceId,
        );
      },
    );
  }

  Future<void> mergeSyncedState(AccountSyncState incoming) =>
      mergeSelectedAccountState(incoming, skipUnchanged: true);

  Future<void> removeLocalAccount({
    required Future<void> Function(String accountId) deleteAccountData,
  }) {
    final id = selectedId;
    if (id == null) return Future<void>.value();
    return removeLocalAccountById(
      accountId: id,
      deleteAccountData: deleteAccountData,
    );
  }

  Future<void> removeLocalAccountById({
    required String accountId,
    required Future<void> Function(String accountId) deleteAccountData,
    bool retainDeviceIdentity = true,
  }) async {
    await removeAccountRecord(
      accountId,
      deleteLocalData: (record) async {
        final id = record.syncState.accountId;
        await deleteAccountData(id);
        final marker = await _deviceIdentityFile(id);
        if (retainDeviceIdentity) {
          // A true device unbind must not retain a revoked device ID.
          await marker.parent.create(recursive: true);
          await atomicWriteString(marker, record.currentDeviceId);
        } else {
          try {
            if (await marker.exists()) await marker.delete();
          } catch (_) {}
        }
      },
    );
  }

  @override
  Future<void> persistAccounts() {
    final operation = _saveTail.then<void>((_) => _writeState());
    _saveTail = operation.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return operation;
  }

  Future<void> _writeState() async {
    final file = await _file();
    await file.parent.create(recursive: true);

    final payload = <String, dynamic>{
      'schemaVersion': 4,
      'selectedAccountId': selectedId,
      'accounts': [for (final record in accounts.values) record.toJson()],
    };

    await atomicWriteString(file, jsonEncode(payload));

    for (final record in accounts.values) {
      final marker = await _deviceIdentityFile(record.syncState.accountId);
      await marker.parent.create(recursive: true);
      await atomicWriteString(marker, record.currentDeviceId);
    }
  }
}

@visibleForTesting
bool isSameDeviceIdentityForAutomaticDedupe({
  required String installationId,
  required String syncTransportId,
  required AccountDevice candidate,
}) {
  final candidateInstallationId = candidate.installationId?.trim();
  if (candidateInstallationId != null &&
      candidateInstallationId.isNotEmpty &&
      candidateInstallationId == installationId.trim()) {
    return true;
  }

  final candidateTransportId = candidate.syncTransportId?.trim();
  return candidateTransportId != null &&
      candidateTransportId.isNotEmpty &&
      candidateTransportId == syncTransportId.trim();
}

String _randomId() => base64UrlEncode(_randomBytes(12)).replaceAll('=', '');

List<int> _randomBytes(int length) {
  final random = Random.secure();
  return List<int>.generate(length, (_) => random.nextInt(256));
}
