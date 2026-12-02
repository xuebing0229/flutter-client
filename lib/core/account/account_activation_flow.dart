import 'dart:convert';

import 'account_local_state.dart';
import 'account_session_logic.dart';
import 'activation_api.dart';
import 'offline_license.dart';

void validateNewAccountCredentials({
  required String accountName,
  required String password,
}) {
  final trimmedName = accountName.trim();
  if (trimmedName.length < 2 || trimmedName.length > 32) {
    throw const FormatException('账号名长度需要在 2–32 个字符之间。');
  }
  if (password.length < 6) {
    throw const FormatException('密码至少需要 6 个字符。');
  }
}

Future<ActivationLicense> verifyAndRedeemAccountActivation({
  required String activationCode,
  required String accountName,
  required String password,
  required OfflineLicenseVerifier verifier,
  required ActivationApiClient activationApi,
  required bool Function(String accountId) hasLocalAccount,
  required Future<String> Function(ActivationLicense license) claimFor,
  required Future<void> Function(String accountId) clearClaim,
}) async {
  validateNewAccountCredentials(
    accountName: accountName,
    password: password,
  );

  final license = await verifier.verify(activationCode);
  if (hasLocalAccount(license.accountId)) {
    throw const FormatException('这个激活码对应的账号已经存在于本机，请直接登录该账号。');
  }

  final claimId = await claimFor(license);
  try {
    final redemption = await activationApi.redeem(
      activationCode: activationCode,
      claimId: claimId,
    );
    if (redemption.accountId != license.accountId ||
        redemption.serial != license.serial) {
      throw const FormatException('激活服务器返回的账号身份与激活码不一致。');
    }
  } on ActivationApiException catch (error) {
    if (error.code == 'already_redeemed' || error.code == 'invalid_code') {
      await clearClaim(license.accountId);
    }
    throw FormatException(error.message);
  }

  return license;
}


/// Persist the retry claim before redeeming, with the native recovery rules.
/// The adapter owns the storage location and ID generation.
Future<String> recoverOrCreateActivationClaim({
  required ActivationLicense license,
  required Future<String?> Function() read,
  required Future<void> Function(String source) write,
  required String Function() newClaimId,
}) async {
  try {
    final source = await read();
    if (source != null && source.trim().isNotEmpty) {
      final decoded = jsonDecode(source);
      if (decoded is Map) {
        final serial = decoded['serial'];
        final claimId = decoded['claimId'];
        if (serial == license.serial &&
            claimId is String && claimId.length >= 16) {
          return claimId;
        }
      }
    }
  } catch (_) {
    // A damaged pending marker can be safely replaced before redemption.
  }

  final claimId = newClaimId();
  await write(jsonEncode(<String, dynamic>{
    'accountId': license.accountId,
    'serial': license.serial,
    'claimId': claimId,
  }));
  return claimId;
}

class ActivatedDeviceIdentity {
  const ActivatedDeviceIdentity({
    required this.id, required this.name, required this.platform,
    this.installationId,
  });
  final String id;
  final String name;
  final String platform;
  final String? installationId;
}

/// The original native post-redemption sequence, now shared by both stores.
/// Device discovery and durable persistence are supplied by the platform.
Future<void> completeLocalAccountActivation({
  required ActivationLicense license,
  required String accountName,
  required String password,
  required Future<ActivatedDeviceIdentity> Function() createDevice,
  required Map<String, LocalAccountRecord> accounts,
  required void Function(String) selectAccount,
  required void Function(AccountStatus) setStatus,
  required Future<void> Function() persist,
  required Future<void> Function(String) clearClaim,
  required void Function() notify,
}) async {
  final device = await createDevice();
  final state = createActivatedAccountState(
    accountId: license.accountId,
    accountName: accountName,
    password: password,
    deviceId: device.id,
    deviceName: device.name,
    platform: device.platform,
    installationId: device.installationId,
  );
  accounts[license.accountId] = LocalAccountRecord(
    syncState: state,
    currentDeviceId: device.id,
    activationSerial: license.serial,
    stayLoggedIn: true,
  );
  selectAccount(license.accountId);
  setStatus(AccountStatus.unlocked);

  // Only clear the retry claim after the local account is durably saved.
  await persist();
  await clearClaim(license.accountId);
  notify();
}

Future<void> activateLocalAccount({
  required String activationCode,
  required String accountName,
  required String password,
  required OfflineLicenseVerifier verifier,
  required ActivationApiClient activationApi,
  required Future<String> Function(ActivationLicense) claimFor,
  required Future<ActivatedDeviceIdentity> Function(ActivationLicense) createDevice,
  required Map<String, LocalAccountRecord> accounts,
  required void Function(String) selectAccount,
  required void Function(AccountStatus) setStatus,
  required Future<void> Function() persist,
  required Future<void> Function(String) clearClaim,
  required void Function() notify,
}) async {
  final license = await verifyAndRedeemAccountActivation(
    activationCode: activationCode,
    accountName: accountName,
    password: password,
    verifier: verifier,
    activationApi: activationApi,
    hasLocalAccount: accounts.containsKey,
    claimFor: claimFor,
    clearClaim: clearClaim,
  );
  await completeLocalAccountActivation(
    license: license,
    accountName: accountName,
    password: password,
    createDevice: () => createDevice(license),
    accounts: accounts,
    selectAccount: selectAccount,
    setStatus: setStatus,
    persist: persist,
    clearClaim: clearClaim,
    notify: notify,
  );
}
