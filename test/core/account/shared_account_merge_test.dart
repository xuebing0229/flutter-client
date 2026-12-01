import 'package:flutter_app/core/account/account_local_state.dart';
import 'package:flutter_app/core/account/account_session_controller.dart';
import 'package:flutter_app/core/account/account_session_logic.dart';
import 'package:flutter_app/core/account/account_state_mutations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
