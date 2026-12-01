import 'package:flutter_app/core/account/account_activation_flow.dart';
import 'package:flutter_app/core/account/account_local_state.dart';
import 'package:flutter_app/core/account/offline_license.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const license = ActivationLicense(accountId: 'account', serial: 'serial');

  test('activation reuses a persisted retry claim', () async {
    String? source;
    var generated = 0;
    Future<String> claim() => recoverOrCreateActivationClaim(
      license: license,
      read: () async => source,
      write: (value) async { source = value; },
      newClaimId: () { generated++; return 'claim-123456789012345'; },
    );
    expect(await claim(), await claim());
    expect(generated, 1);
    source = 'invalid';
    await claim();
    expect(generated, 2);
  });

  test('activation clears retry metadata only after persistence succeeds', () async {
    final accounts = <String, LocalAccountRecord>{};
    final events = <String>[];
    String? selected;
    var status = AccountStatus.unactivated;
    Future<void> activate({required bool failSave}) => completeLocalAccountActivation(
      license: license, accountName: '  test  ', password: 'password',
      createDevice: () async => const ActivatedDeviceIdentity(
        id: 'device', name: 'test device', platform: 'web',
      ),
      accounts: accounts,
      selectAccount: (id) => selected = id,
      setStatus: (value) => status = value,
      persist: () async {
        events.add('save');
        if (failSave) throw StateError('storage unavailable');
      },
      clearClaim: (_) async { events.add('clear'); },
      notify: () { events.add('notify'); },
    );
    await expectLater(activate(failSave: true), throwsStateError);
    expect(events, ['save']);
    events.clear();
    await activate(failSave: false);
    expect(events, ['save', 'clear', 'notify']);
    expect(selected, license.accountId);
    expect(status, AccountStatus.unlocked);
    expect(accounts[license.accountId]!.syncState.accountName, 'test');
    expect(accounts[license.accountId]!.activationSerial, license.serial);
  });
}
