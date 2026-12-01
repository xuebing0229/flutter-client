import 'package:flutter_app/core/account/account_local_state.dart';
import 'package:flutter_app/core/account/account_session_controller.dart';
import 'package:flutter_app/core/account/account_session_logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('removing an unselected account never changes the selected session', () async {
    LocalAccountRecord record(String id) => LocalAccountRecord(
      syncState: createActivatedAccountState(
        accountId: id, accountName: id, password: 'password',
        deviceId: 'device-$id', deviceName: 'device', platform: 'web',
      ),
      currentDeviceId: 'device-$id', stayLoggedIn: true,
    );
    final accounts = {'one': record('one'), 'two': record('two')};
    String? selected = 'one';
    var status = AccountStatus.unlocked;
    final deleted = <String>[];
    var saves = 0;
    final controller = AccountSessionController(
      accounts: accounts, getSelectedAccountId: () => selected,
      setSelectedAccountId: (id) => selected = id,
      getStatus: () => status, setStatus: (value) => status = value,
      persist: () async { saves++; }, notify: () {},
      touchForLogin: (record) async => record.syncState,
    );
    await controller.removeLocalAccountById('two', deleteLocalData: (record) async {
      deleted.add(record.syncState.accountId);
    });
    expect(accounts.keys, ['one']);
    expect(selected, 'one');
    expect(status, AccountStatus.unlocked);
    await controller.removeLocalAccountById('one', deleteLocalData: (record) async {
      deleted.add(record.syncState.accountId);
    });
    expect(accounts, isEmpty);
    expect(selected, isNull);
    expect(status, AccountStatus.unactivated);
    expect(deleted, ['two', 'one']);
    expect(saves, 2);
  });
}
