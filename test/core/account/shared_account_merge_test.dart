import 'dart:async';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_app/core/account/device_descriptor.dart';

import 'package:flutter_app/core/account/account_models.dart';
import 'package:flutter_app/core/account/account_local_state.dart';
import 'session_fixture.dart';
import 'package:flutter_app/core/account/account_session_logic.dart';
import 'package:flutter_app/core/account/account_state_mutations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('browser names reuse device info browser detection', () {
    expect(DeviceDescriptor.webDeviceName(BrowserName.chrome), 'Chrome 网页端');
    expect(DeviceDescriptor.webDeviceName(BrowserName.edge), 'Edge 网页端');
    expect(DeviceDescriptor.webDeviceName(BrowserName.firefox), 'Firefox 网页端');
    expect(DeviceDescriptor.webDeviceName(BrowserName.safari), 'Safari 网页端');
    expect(DeviceDescriptor.webDeviceName(BrowserName.unknown), '网页设备');
  });

  test('legacy web name upgrades only the local default; manual names win', () {
    final state = createActivatedAccountState(
      accountId: 'account',
      accountName: 'test',
      password: 'password',
      deviceId: 'web-local',
      deviceName: '网页设备',
      platform: 'web',
      now: DateTime.utc(2026, 1, 1),
    );
    final withPeer = touchAccountDeviceState(
      state,
      deviceId: 'web-other',
      createIfMissing: true,
      defaultName: '网页设备',
      platform: 'web',
    );
    final upgraded = upgradeDefaultWebDeviceName(
      withPeer, deviceId: 'web-local', browserName: 'Edge 网页端',
    );
    expect(upgraded.devices['web-local']!.name, 'Edge 网页端');
    expect(upgraded.devices['web-other']!.name, '网页设备');
    expect(upgraded.devices['web-local']!.firstSeenAt,
        withPeer.devices['web-local']!.firstSeenAt);
    expect(upgraded.devices['web-local']!.lastSeenAt,
        withPeer.devices['web-local']!.lastSeenAt);
    expect(upgraded.merge(withPeer).devices['web-local']!.name, 'Edge 网页端');
    final manual = renameAccountDeviceState(
      withPeer, deviceId: 'web-local', name: '我的浏览器',
    );
    expect(upgraded.merge(manual).devices['web-local']!.name, '我的浏览器');
    final manuallyGeneric = renameAccountDeviceState(
      withPeer, deviceId: 'web-local', name: '网页设备',
    );
    expect(upgradeDefaultWebDeviceName(
      manuallyGeneric, deviceId: 'web-local', browserName: 'Edge 网页端',
    ), same(manuallyGeneric));
  });


  test('failed adoption does not undo a later logout', () async {
    final state = createActivatedAccountState(
      accountId: 'account',
      accountName: 'test',
      password: 'password',
      deviceId: 'existing-device-001',
      deviceName: 'phone',
      platform: 'android',
    );
    final session = TestSession({
      'account': LocalAccountRecord(
        syncState: state,
        currentDeviceId: 'existing-device-001',
        stayLoggedIn: true,
      ),
    }, 'account');
    addTearDown(session.dispose);
    final write = Completer<void>();
    session.pendingSave = write.future;
    final pending = session.adoptAccount(
      state,
      stayLoggedIn: true,
      newDeviceId: () => 'new-device',
      resolveDevice: (_, _) async => throw StateError('existing device'),
    );
    final failed = expectLater(pending, throwsStateError);
    await session.returnToAccountChooser();
    write.completeError(StateError('save failed'));
    await failed;
    expect(session.accountId, isNull);
    expect(session.status, AccountStatus.unactivated);
    expect(session.records['account']!.stayLoggedIn, isFalse);
  });

  test('delayed adoption cannot replace a newer session selection', () async {
    final state = createActivatedAccountState(
      accountId: 'account',
      accountName: 'test',
      password: 'password',
      deviceId: 'existing-device-001',
      deviceName: 'phone',
      platform: 'android',
    );
    final session = TestSession({
      'account': LocalAccountRecord(
        syncState: state,
        currentDeviceId: 'existing-device-001',
        stayLoggedIn: true,
      ),
    }, 'account');
    addTearDown(session.dispose);
    final other = createActivatedAccountState(
      accountId: 'other',
      accountName: 'other',
      password: 'password',
      deviceId: 'other-device-001',
      deviceName: 'other',
      platform: 'android',
    );
    final identity = Completer<({String deviceName, String platform,
      String? installationId, String? installationDeviceId,
      String? rememberedDeviceId})>();
    final pending = session.adoptAccount(
      other,
      newDeviceId: () => 'new-device',
      resolveDevice: (_, _) => identity.future,
    );
    final failed = expectLater(pending, throwsFormatException);
    await session.returnToAccountChooser();
    identity.complete((deviceName: 'new', platform: 'android',
      installationId: null, installationDeviceId: null,
      rememberedDeviceId: null));
    await failed;
    expect(session.accountId, isNull);
    expect(session.records.containsKey('other'), isFalse);
  });

  test(
    'a failed sign-in write leaves the session locked and retryable',
    () async {
      final state = createActivatedAccountState(
        accountId: 'account',
        accountName: 'test',
        password: 'password',
        deviceId: 'device-1',
        deviceName: 'phone',
        platform: 'android',
      );
      final session = TestSession({
        'account': LocalAccountRecord(
          syncState: state,
          currentDeviceId: 'device-1',
          stayLoggedIn: true,
        ),
      }, 'account');
      addTearDown(session.dispose);
      await session.lock();
      session.failSave = true;
      Future<bool> signIn() =>
          session.unlock(accountName: 'test', password: 'password');
      await expectLater(signIn(), throwsStateError);
      expect(session.status, AccountStatus.locked);
      expect(session.accountPassword, isNull);
      expect(session.records['account']!.stayLoggedIn, isFalse);
      session.failSave = false;
      expect(await signIn(), isTrue);
      expect(session.status, AccountStatus.unlocked);
      expect(session.records['account']!.stayLoggedIn, isTrue);
    },
  );

  test(
    'delayed device updates cannot undo logout or unlock another account',
    () async {
      final state = createActivatedAccountState(
        accountId: 'account',
        accountName: 'test',
        password: 'password',
        deviceId: 'existing-device-001',
        deviceName: 'phone',
        platform: 'android',
      );
      final accounts = {
        'account': LocalAccountRecord(
          syncState: state,
          currentDeviceId: 'existing-device-001',
          stayLoggedIn: true,
        ),
      };
      final activity = Completer<AccountSyncState>();
      final login = Completer<AccountSyncState>();
      final session = TestSession(accounts, 'account');
      addTearDown(session.dispose);
      session.login = login.future;
      final pending = session.recordDeviceActivity(
        touch: (_) => activity.future,
      );
      await session.lock();
      activity.complete(
        touchAccountDeviceState(
          state,
          deviceId: 'existing-device-001',
          createIfMissing: false,
          now: DateTime.now().add(const Duration(minutes: 5)),
        ),
      );
      await pending;
      expect(session.records['account']!.stayLoggedIn, isFalse);
      expect(session.status, AccountStatus.locked);

      final signIn = session.unlock(accountName: 'test', password: 'password');
      await session.returnToAccountChooser();
      login.complete(state);
      expect(await signIn, isFalse);
      expect(session.accountId, isNull);
      expect(session.status, AccountStatus.unactivated);
      expect(session.records['account']!.stayLoggedIn, isFalse);
    },
  );

  test('rejoining never resurrects a locally revoked preferred device', () {
    const revokedId = 'revoked-device-0001';
    const rememberedId = 'remembered-device-001';
    final state = createActivatedAccountState(
      accountId: 'account',
      accountName: 'test',
      password: 'password',
      deviceId: revokedId,
      deviceName: 'old',
      platform: 'web',
      now: DateTime.utc(2026),
    );
    final withOther = touchAccountDeviceState(
      state,
      deviceId: 'other',
      createIfMissing: true,
    );
    final revoked = revokeAccountDeviceState(
      withOther,
      currentDeviceId: 'other',
      deviceId: revokedId,
    );
    expect(
      selectAccountAdoptionDeviceId(
        state: revoked,
        preferredDeviceId: revokedId,
        rememberedDeviceId: rememberedId,
        newDeviceId: () => 'fresh',
      ),
      rememberedId,
    );
    expect(
      selectAccountAdoptionDeviceId(
        state: revoked,
        preferredDeviceId: revokedId,
        rememberedDeviceId: revokedId,
        newDeviceId: () => 'fresh',
      ),
      'fresh',
    );
  });

  test(
    'shared adoption retains metadata, applies revocation and rolls back failed saves',
    () async {
      final state = createActivatedAccountState(
        accountId: 'account',
        accountName: 'test',
        password: 'password',
        deviceId: 'existing-device-001',
        deviceName: 'custom name',
        platform: 'windows',
      );
      final record = LocalAccountRecord(
        syncState: state,
        currentDeviceId: 'existing-device-001',
        stayLoggedIn: true,
        activationSerial: 'serial',
      );
      final accounts = {'account': record};
      final controller = TestSession(accounts, 'account');
      addTearDown(controller.dispose);
      controller.failSave = true;
      final remote = touchAccountDeviceState(
        state,
        deviceId: 'other',
        createIfMissing: true,
      );
      final revoked = revokeAccountDeviceState(
        remote,
        currentDeviceId: 'other',
        deviceId: record.currentDeviceId,
      );
      Future<LocalAccountRecord> adopt() => controller.adoptAccount(
        revoked,
        newDeviceId: () => 'new-device',
        resolveDevice: (_, _) async =>
            throw StateError('must retain existing device'),
      );
      await expectLater(adopt(), throwsStateError);
      expect(controller.records['account'], same(record));
      expect(controller.status, AccountStatus.unlocked);
      controller.failSave = false;
      final adopted = await adopt();
      expect(adopted.activationSerial, 'serial');
      expect(
        adopted.syncState.devices[record.currentDeviceId]!.name,
        'custom name',
      );
      expect(controller.status, AccountStatus.revoked);
    },
  );

  test(
    'remote account merge does not echo identical browser state and applies revocation',
    () async {
      final state = createActivatedAccountState(
        accountId: 'account',
        accountName: 'test',
        password: 'password',
        deviceId: 'browser',
        deviceName: 'browser',
        platform: 'web',
        now: DateTime.utc(2026),
      );
      final accounts = <String, LocalAccountRecord>{
        'account': LocalAccountRecord(
          syncState: state,
          currentDeviceId: 'browser',
          stayLoggedIn: true,
        ),
      };
      var notices = 0;
      final session = TestSession(accounts, 'account');
      addTearDown(session.dispose);
      session.addListener(() => notices++);
      await session.mergeSelectedAccountState(state, skipUnchanged: true);
      expect(session.saves, 0);
      expect(notices, 0);
      final remote = touchAccountDeviceState(
        state,
        deviceId: 'other',
        createIfMissing: true,
        platform: 'windows',
      );
      final revoked = revokeAccountDeviceState(
        remote,
        currentDeviceId: 'other',
        deviceId: 'browser',
      );
      await session.mergeSelectedAccountState(revoked, skipUnchanged: true);
      expect(session.status, AccountStatus.revoked);
      expect(
        session.records['account']!.syncState.isRevoked('browser'),
        isTrue,
      );
      expect(session.saves, 1);
      expect(notices, 1);
      await session.recordDeviceActivity(
        touch: (_) async {
          fail('revoked devices must not be touched');
        },
      );
      expect(session.saves, 1);
    },
  );
}
