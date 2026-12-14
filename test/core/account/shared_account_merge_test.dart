import 'dart:async';

import 'package:flutter_app/core/account/account_models.dart';
import 'package:flutter_app/core/account/account_local_state.dart';
import 'package:flutter_app/core/account/account_session_controller.dart';
import 'package:flutter_app/core/account/account_session_logic.dart';
import 'package:flutter_app/core/account/account_state_mutations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('delayed device updates cannot undo logout or unlock another account', () async {
    final state = createActivatedAccountState(
      accountId: 'account', accountName: 'test', password: 'password',
      deviceId: 'existing-device-001', deviceName: 'phone', platform: 'android',
    );
    final accounts = {'account': LocalAccountRecord(
      syncState: state, currentDeviceId: 'existing-device-001', stayLoggedIn: true,
    )};
    String? selected = 'account';
    var status = AccountStatus.unlocked;
    final activity = Completer<AccountSyncState>();
    final login = Completer<AccountSyncState>();
    final session = AccountSessionController(
      accounts: accounts, getSelectedAccountId: () => selected,
      setSelectedAccountId: (value) => selected = value,
      getStatus: () => status, setStatus: (value) => status = value,
      persist: () async {}, notify: () {}, touchForLogin: (_) => login.future,
    );
    final pending = session.touchCurrentDevice(touch: (_) => activity.future);
    await session.lock();
    activity.complete(touchAccountDeviceState(state, deviceId: 'existing-device-001',
      createIfMissing: false, now: DateTime.now().add(const Duration(minutes: 5))));
    await pending;
    expect(accounts['account']!.stayLoggedIn, isFalse);
    expect(status, AccountStatus.locked);

    final signIn = session.unlock(accountName: 'test', password: 'password');
    await session.returnToAccountChooser();
    login.complete(state);
    expect(await signIn, isFalse);
    expect(selected, isNull);
    expect(status, AccountStatus.unactivated);
    expect(accounts['account']!.stayLoggedIn, isFalse);
  });

  test('rejoining never resurrects a locally revoked preferred device', () {
    const revokedId = 'revoked-device-0001';
    const rememberedId = 'remembered-device-001';
    final state = createActivatedAccountState(
      accountId: 'account', accountName: 'test', password: 'password',
      deviceId: revokedId, deviceName: 'old', platform: 'web',
      now: DateTime.utc(2026),
    );
    final withOther = touchAccountDeviceState(
      state, deviceId: 'other', createIfMissing: true,
    );
    final revoked = revokeAccountDeviceState(
      withOther, currentDeviceId: 'other', deviceId: revokedId,
    );
    expect(selectAccountAdoptionDeviceId(
      state: revoked, preferredDeviceId: revokedId,
      rememberedDeviceId: rememberedId, newDeviceId: () => 'fresh',
    ), rememberedId);
    expect(selectAccountAdoptionDeviceId(
      state: revoked, preferredDeviceId: revokedId,
      rememberedDeviceId: revokedId, newDeviceId: () => 'fresh',
    ), 'fresh');
  });

  test('shared adoption retains metadata, applies revocation and rolls back failed saves', () async {
    final state = createActivatedAccountState(
      accountId: 'account', accountName: 'test', password: 'password',
      deviceId: 'existing-device-001', deviceName: 'custom name', platform: 'windows',
    );
    final record = LocalAccountRecord(
      syncState: state, currentDeviceId: 'existing-device-001',
      stayLoggedIn: true, activationSerial: 'serial',
    );
    final accounts = {'account': record};
    String? selected = 'account';
    var status = AccountStatus.unlocked;
    var failSave = true;
    final controller = AccountSessionController(
      accounts: accounts, getSelectedAccountId: () => selected,
      setSelectedAccountId: (value) => selected = value,
      getStatus: () => status, setStatus: (value) => status = value,
      persist: () async { if (failSave) throw StateError('save failed'); },
      notify: () {}, touchForLogin: (record) async => record.syncState,
    );
    final remote = touchAccountDeviceState(
      state, deviceId: 'other', createIfMissing: true,
    );
    final revoked = revokeAccountDeviceState(
      remote, currentDeviceId: 'other', deviceId: record.currentDeviceId,
    );
    Future<LocalAccountRecord> adopt() => controller.adoptAccount(
      revoked, newDeviceId: () => 'new-device',
      resolveDevice: (_, _) async => throw StateError('must retain existing device'),
    );
    await expectLater(adopt(), throwsStateError);
    expect(accounts['account'], same(record));
    expect(status, AccountStatus.unlocked);
    failSave = false;
    final adopted = await adopt();
    expect(adopted.activationSerial, 'serial');
    expect(adopted.syncState.devices[record.currentDeviceId]!.name, 'custom name');
    expect(status, AccountStatus.revoked);
  });

  test('remote account merge does not echo identical browser state and applies revocation', () async {
    final state = createActivatedAccountState(
      accountId: 'account', accountName: 'test', password: 'password',
      deviceId: 'browser', deviceName: 'browser', platform: 'web',
      now: DateTime.utc(2026),
    );
    final accounts = <String, LocalAccountRecord>{
      'account': LocalAccountRecord(
        syncState: state, currentDeviceId: 'browser', stayLoggedIn: true,
      ),
    };
    var status = AccountStatus.unlocked;
    var saves = 0;
    var notices = 0;
    final session = AccountSessionController(
      accounts: accounts,
      getSelectedAccountId: () => 'account',
      setSelectedAccountId: (_) {},
      getStatus: () => status,
      setStatus: (value) => status = value,
      persist: () async { saves++; },
      notify: () { notices++; },
      touchForLogin: (record) async => record.syncState,
    );
    await session.mergeSelectedAccountState(state, skipUnchanged: true);
    expect(saves, 0);
    expect(notices, 0);
    final remote = touchAccountDeviceState(
      state, deviceId: 'other', createIfMissing: true, platform: 'windows',
    );
    final revoked = revokeAccountDeviceState(
      remote, currentDeviceId: 'other', deviceId: 'browser',
    );
    await session.mergeSelectedAccountState(revoked, skipUnchanged: true);
    expect(status, AccountStatus.revoked);
    expect(accounts['account']!.syncState.isRevoked('browser'), isTrue);
    expect(saves, 1);
    expect(notices, 1);
    await session.touchCurrentDevice(touch: (_) async {
      fail('revoked devices must not be touched');
    });
    expect(saves, 1);
  });
}
