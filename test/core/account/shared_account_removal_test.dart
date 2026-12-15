import 'package:flutter_app/core/account/account_local_state.dart';
import 'session_fixture.dart';
import 'package:flutter_app/core/account/account_session_logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'removing an unselected account never changes the selected session',
    () async {
      LocalAccountRecord record(String id) => LocalAccountRecord(
        syncState: createActivatedAccountState(
          accountId: id,
          accountName: id,
          password: 'password',
          deviceId: 'device-$id',
          deviceName: 'device',
          platform: 'web',
        ),
        currentDeviceId: 'device-$id',
        stayLoggedIn: true,
      );
      final accounts = {'one': record('one'), 'two': record('two')};
      final deleted = <String>[];
      final controller = TestSession(accounts, 'one');
      addTearDown(controller.dispose);
      await controller.removeAccountRecord(
        'two',
        deleteLocalData: (record) async {
          deleted.add(record.syncState.accountId);
        },
      );
      expect(controller.records.keys, ['one']);
      expect(controller.accountId, 'one');
      expect(controller.status, AccountStatus.unlocked);
      await controller.removeAccountRecord(
        'one',
        deleteLocalData: (record) async {
          deleted.add(record.syncState.accountId);
        },
      );
      expect(controller.records, isEmpty);
      expect(controller.accountId, isNull);
      expect(controller.status, AccountStatus.unactivated);
      expect(deleted, ['two', 'one']);
      expect(controller.saves, 2);
    },
  );
}
