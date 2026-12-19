import 'dart:async';
import 'dart:convert';
import 'package:flutter_app/core/sync/sync_merge_engine.dart';
import 'package:flutter_app/core/sync/sync_models.dart';
import 'dart:typed_data';
import 'package:flutter_app/features/imports/data/screenshot_import_history_common.dart';

import 'package:flutter_app/core/account/account_models.dart';
import 'package:flutter_app/core/sync/public_peer_sync_service.dart';
import 'package:flutter_app/core/sync/public_relay_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'offline peer does not cause repeated relay traffic and still syncs on later startup',
    () async {
      final hub = _RelayHub();
      final nativeDevice = AccountDevice(
        id: 'native-device',
        name: '手机',
        platform: 'android',
        firstSeenAt: DateTime.utc(2026, 1, 1),
        lastSeenAt: DateTime.utc(2026, 1, 1),
      );
      final webDevice = AccountDevice(
        id: 'web-device',
        name: '网页设备',
        platform: 'web',
        firstSeenAt: DateTime.utc(2026, 1, 2),
        lastSeenAt: DateTime.utc(2026, 1, 2),
      );

      AccountSyncState nativeState = _state(
        devices: <String, AccountDevice>{
          nativeDevice.id: nativeDevice,
          webDevice.id: webDevice,
        },
      );
      AccountSyncState webState = _state(
        devices: <String, AccountDevice>{
          nativeDevice.id: nativeDevice,
          webDevice.id: webDevice,
        },
      );

      final webRecords = <Map<String, dynamic>>[
        <String, dynamic>{
          'kind': 'order',
          'id': 'order-1',
          'marker': 'edited-on-web',
        },
      ];
      List<Map<String, dynamic>> nativeReceived = const [];
      final received = Completer<void>();

      final web = PublicPeerSyncService(
        accountId: webState.accountId,
        deviceId: webDevice.id,
        captureAccountState: () => webState,
        mergeAccountState: (incoming) async {
          webState = webState.merge(incoming);
        },
        exportRecords: () async => webRecords,
        mergeRecords: (_) async {},
        relayFactory: hub.createClient,
        heartbeatInterval: const Duration(milliseconds: 20),
      );
      addTearDown(web.dispose);

      await web.start();

      // Let the first record manifest be sent while the native peer is offline. The
      // relay deliberately has no offline queue, so this attempt is dropped.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(web.lastSuccessfulSyncAt, isNull);

      // Multiple local heartbeat intervals must stay completely idle while
      // the known peer is offline. This protects the public relay quota.
      final publishCountWhileOffline = hub.publishCount;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(hub.publishCount, publishCountWhileOffline);

      final native = PublicPeerSyncService(
        accountId: nativeState.accountId,
        deviceId: nativeDevice.id,
        captureAccountState: () => nativeState,
        mergeAccountState: (incoming) async {
          nativeState = nativeState.merge(incoming);
        },
        exportRecords: () async => const <Map<String, dynamic>>[],
        mergeRecords: (incoming) async {
          nativeReceived = [
            for (final item in incoming) Map<String, dynamic>.from(item),
          ];
          if (!received.isCompleted) received.complete();
        },
        relayFactory: hub.createClient,
        heartbeatInterval: const Duration(milliseconds: 20),
      );
      addTearDown(native.dispose);

      await native.start();

      // Native startup itself announces presence. Web receives that manifest
      // and answers once with its latest records; no polling/retry loop is needed.
      await received.future.timeout(const Duration(seconds: 1));

      expect(nativeReceived, webRecords);
      expect(nativeState.devices, contains(webDevice.id));

      // The sender only marks the transfer successful after the receiving peer
      // has processed it and returned the encrypted acknowledgement.
      final deadline = DateTime.now().add(const Duration(seconds: 1));
      while (web.lastSuccessfulSyncAt == null &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(web.lastSuccessfulSyncAt, isNotNull);

      final nativeDeadline = DateTime.now().add(const Duration(seconds: 1));
      while (native.lastSuccessfulSyncAt == null &&
          DateTime.now().isBefore(nativeDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(native.lastSuccessfulSyncAt, isNotNull);

      // Once both directions are acknowledged, the protocol must become idle
      // instead of bouncing manifests or deltas forever.
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final settledPublishCount = hub.publishCount;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(hub.publishCount, settledPublishCount);
    },
  );

  test('unchanged relay checks stay idle and real deltas report transmission', () async {
    final hub = _RelayHub();
    final device = AccountDevice(
      id: 'native-device',
      name: '手机',
      platform: 'android',
      firstSeenAt: DateTime.utc(2026, 1, 1),
      lastSeenAt: DateTime.utc(2026, 1, 1),
    );
    final peer = AccountDevice(
      id: 'web-device',
      name: '网页设备',
      platform: 'web',
      firstSeenAt: DateTime.utc(2026, 1, 2),
      lastSeenAt: DateTime.utc(2026, 1, 2),
    );
    final state = _state(devices: {device.id: device, peer.id: peer});
    final records = <Map<String, dynamic>>[
      {'kind': 'order', 'id': 'order-1', 'value': 1},
    ];
    final service = PublicPeerSyncService(
      accountId: state.accountId,
      deviceId: device.id,
      captureAccountState: () => state,
      mergeAccountState: (_) async {},
      exportRecords: () async => [
        for (final record in records) Map<String, dynamic>.from(record),
      ],
      mergeRecords: (_) async {},
      relayFactory: hub.createClient,
      heartbeatInterval: const Duration(milliseconds: 20),
    );
    addTearDown(service.dispose);
    await service.start();
    final busyStates = <bool>[];
    service.addListener(() => busyStates.add(service.syncing));
    final baseline = hub.publishCount;

    for (var i = 0; i < 3; i++) {
      service.requestSync(immediate: true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(busyStates, isNot(contains(true)));
    expect(hub.publishCount, baseline);

    records.single['value'] = 2;
    service.requestSync(immediate: true);
    final deadline = DateTime.now().add(const Duration(seconds: 1));
    while (hub.publishCount == baseline && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(hub.publishCount, greaterThan(baseline));
    expect(busyStates, contains(true));
    expect(service.syncing, isFalse);
  });

  test('manual reconciliation repairs a missed handshake without local edits',
      () async {
    final hub = _RelayHub()..dropMessages = true;
    final nativeDevice = AccountDevice(
      id: 'native',
      name: '手机',
      platform: 'android',
      firstSeenAt: DateTime.utc(2026, 1, 1),
      lastSeenAt: DateTime.utc(2026, 1, 1),
    );
    final webDevice = AccountDevice(
      id: 'web',
      name: '网页设备',
      platform: 'web',
      firstSeenAt: DateTime.utc(2026, 1, 2),
      lastSeenAt: DateTime.utc(2026, 1, 2),
    );
    final updatedWebDevice = webDevice.copyWith(
      lastSeenAt: DateTime.utc(2026, 12, 1),
    );
    var nativeState = _state(devices: {
      nativeDevice.id: nativeDevice,
      webDevice.id: webDevice,
    });
    var webState = _state(devices: {
      nativeDevice.id: nativeDevice,
      webDevice.id: updatedWebDevice,
    });
    final records = <Map<String, dynamic>>[
      {'kind': 'order', 'id': 'order-1', 'value': 2},
    ];
    final received = Completer<void>();
    final webRecords = <Map<String, dynamic>>[];
    final native = PublicPeerSyncService(
      accountId: nativeState.accountId,
      deviceId: nativeDevice.id,
      captureAccountState: () => nativeState,
      mergeAccountState: (incoming) async {
        nativeState = nativeState.merge(incoming);
      },
      exportRecords: () async => records,
      mergeRecords: (_) async {},
      shouldTargetDevice: (device) => device.platform == 'web',
      relayFactory: hub.createClient,
      heartbeatInterval: const Duration(milliseconds: 20),
    );
    final web = PublicPeerSyncService(
      accountId: webState.accountId,
      deviceId: webDevice.id,
      captureAccountState: () => webState,
      mergeAccountState: (incoming) async {
        webState = webState.merge(incoming);
      },
      exportRecords: () async => webRecords,
      mergeRecords: (incoming) async {
        webRecords.addAll(incoming);
        if (!received.isCompleted) received.complete();
      },
      relayFactory: hub.createClient,
      heartbeatInterval: const Duration(milliseconds: 20),
    );
    addTearDown(native.dispose);
    addTearDown(web.dispose);
    await native.start();
    await web.start();
    expect(native.connected, isTrue);
    expect(web.connected, isTrue);
    expect(webRecords, isEmpty);

    hub.dropMessages = false;
    web.requestReconciliation();
    await received.future.timeout(const Duration(seconds: 2));
    expect(webRecords, records);
    expect(nativeState.devices[webDevice.id]!.lastSeenAt,
        updatedWebDevice.lastSeenAt);

    await Future<void>.delayed(const Duration(milliseconds: 100));
    final count = hub.publishCount;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(hub.publishCount, count);
  });

  test('daily relay sends only changed SyncRecords', () async {
    final hub = _RelayHub();
    final aDevice = AccountDevice(
      id: 'device-a',
      name: '电脑',
      platform: 'windows',
      firstSeenAt: DateTime.utc(2026, 1, 1),
      lastSeenAt: DateTime.utc(2026, 1, 1),
    );
    final bDevice = AccountDevice(
      id: 'device-b',
      name: '网页设备',
      platform: 'web',
      firstSeenAt: DateTime.utc(2026, 1, 2),
      lastSeenAt: DateTime.utc(2026, 1, 2),
    );
    final devices = <String, AccountDevice>{
      aDevice.id: aDevice,
      bDevice.id: bDevice,
    };

    AccountSyncState aState = _state(devices: devices);
    AccountSyncState bState = _state(devices: devices);
    final aRecords = <Map<String, dynamic>>[
      <String, dynamic>{'kind': 'order', 'id': 'order-1', 'value': 1},
      <String, dynamic>{'kind': 'order', 'id': 'order-2', 'value': 2},
    ];
    final bRecords = <Map<String, dynamic>>[
      for (final item in aRecords) Map<String, dynamic>.from(item),
    ];
    final receivedBatches = <List<Map<String, dynamic>>>[];
    final receivedByA = <Map<String, dynamic>>[];

    final a = PublicPeerSyncService(
      accountId: aState.accountId,
      deviceId: aDevice.id,
      captureAccountState: () => aState,
      mergeAccountState: (incoming) async {
        aState = aState.merge(incoming);
      },
      exportRecords: () async => [
        for (final item in aRecords) Map<String, dynamic>.from(item),
      ],
      mergeRecords: (incoming) async {
        receivedByA.addAll(incoming);
        for (final record in incoming) {
          final index = aRecords.indexWhere((item) => item['id'] == record['id']);
          if (index >= 0) aRecords[index] = Map<String, dynamic>.from(record);
        }
      },
      relayFactory: hub.createClient,
      heartbeatInterval: const Duration(milliseconds: 20),
    );
    addTearDown(a.dispose);

    final b = PublicPeerSyncService(
      accountId: bState.accountId,
      deviceId: bDevice.id,
      captureAccountState: () => bState,
      mergeAccountState: (incoming) async {
        bState = bState.merge(incoming);
      },
      exportRecords: () async => [
        for (final item in bRecords) Map<String, dynamic>.from(item),
      ],
      mergeRecords: (incoming) async {
        receivedBatches.add([
          for (final item in incoming) Map<String, dynamic>.from(item),
        ]);
        for (final incomingRecord in incoming) {
          final id = incomingRecord['id'];
          final index = bRecords.indexWhere((item) => item['id'] == id);
          if (index >= 0) {
            bRecords[index] = Map<String, dynamic>.from(incomingRecord);
          } else {
            bRecords.add(Map<String, dynamic>.from(incomingRecord));
          }
        }
      },
      relayFactory: hub.createClient,
      heartbeatInterval: const Duration(milliseconds: 20),
    );
    addTearDown(b.dispose);

    await b.start();
    await a.start();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    receivedBatches.clear();
    receivedByA.clear();
    // B has an unsent local change when A's unrelated delta arrives.
    bRecords[1]['value'] = 77;

    aRecords[0] = <String, dynamic>{
      'kind': 'order',
      'id': 'order-1',
      'value': 99,
    };
    a.requestSync(immediate: true);

    final deadline = DateTime.now().add(const Duration(seconds: 1));
    while (receivedBatches.isEmpty && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(receivedBatches, isNotEmpty);
    expect(receivedBatches.last, hasLength(1));
    expect(receivedBatches.last.single['id'], 'order-1');
    expect(receivedBatches.last.single['value'], 99);

    await Future<void>.delayed(const Duration(milliseconds: 80));
    b.requestSync(immediate: true);
    final reverseDeadline = DateTime.now().add(const Duration(seconds: 1));
    while (receivedByA.isEmpty && DateTime.now().isBefore(reverseDeadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(receivedByA, hasLength(1));
    expect(receivedByA.single['id'], 'order-2');
    expect(receivedByA.single['value'], 77);
  });

  test('relay reuses grow-only screenshot import history across platforms',
      () async {
    final hub = _RelayHub();
    final aDevice = AccountDevice(
      id: 'history-native',
      name: '电脑',
      platform: 'windows',
      firstSeenAt: DateTime.utc(2026, 1, 1),
      lastSeenAt: DateTime.utc(2026, 1, 1),
    );
    final bDevice = AccountDevice(
      id: 'history-web',
      name: '网页设备',
      platform: 'web',
      firstSeenAt: DateTime.utc(2026, 1, 2),
      lastSeenAt: DateTime.utc(2026, 1, 2),
    );
    final devices = <String, AccountDevice>{
      aDevice.id: aDevice,
      bDevice.id: bDevice,
    };
    AccountSyncState aState = _state(devices: devices);
    AccountSyncState bState = _state(devices: devices);
    final aHistory = <String>{'orders|image-a|0'};
    final bHistory = <String>{'orders|image-b|1'};

    PublicPeerSyncService service({
      required AccountDevice device,
      required AccountSyncState Function() state,
      required Future<void> Function(AccountSyncState) mergeState,
      required Set<String> history,
    }) {
      return PublicPeerSyncService(
        accountId: state().accountId,
        deviceId: device.id,
        captureAccountState: state,
        mergeAccountState: mergeState,
        exportRecords: () async => const <Map<String, dynamic>>[],
        mergeRecords: (_) async {},
        captureImportHistory: () async => Set<String>.from(history),
        mergeImportHistory: (incoming) async => history.addAll(incoming),
        relayFactory: hub.createClient,
        heartbeatInterval: const Duration(milliseconds: 20),
      );
    }

    final b = service(
      device: bDevice,
      state: () => bState,
      mergeState: (incoming) async {
        bState = bState.merge(incoming);
      },
      history: bHistory,
    );
    addTearDown(b.dispose);
    final a = service(
      device: aDevice,
      state: () => aState,
      mergeState: (incoming) async {
        aState = aState.merge(incoming);
      },
      history: aHistory,
    );
    addTearDown(a.dispose);

    await b.start();
    await a.start();

    final deadline = DateTime.now().add(const Duration(seconds: 1));
    while ((aHistory.length < 2 || bHistory.length < 2) &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(aHistory, containsAll(<String>['orders|image-a|0', 'orders|image-b|1']));
    expect(bHistory, containsAll(<String>['orders|image-a|0', 'orders|image-b|1']));
  });
  test('auxiliary price and pet metadata use the delta channel, not workspace records', () async {
    final hub = _RelayHub();
    final aDevice = AccountDevice(id: 'aux-native', name: '电脑', platform: 'windows',
      firstSeenAt: DateTime.utc(2026), lastSeenAt: DateTime.utc(2026));
    final bDevice = AccountDevice(id: 'aux-web', name: '网页', platform: 'web',
      firstSeenAt: DateTime.utc(2026), lastSeenAt: DateTime.utc(2026));
    final state = _state(devices: {aDevice.id: aDevice, bDevice.id: bDevice});
    final aPrices = ScreenshotPriceMemory()
      ..addRecord({'key': 'shop', 'price': 100, 'updatedAt': 1});
    final bPrices = ScreenshotPriceMemory();
    const path = 'desktop-pet/presets/pet/imageA-rev1.png';
    final aAssets = <String, Uint8List>{path: Uint8List.fromList([1, 2, 3])};
    final bAssets = <String, Uint8List>{};
    var bPet = false;
    var writes = 0;
    var coreMerges = 0;

    final native = PublicPeerSyncService(
      accountId: state.accountId, deviceId: aDevice.id,
      captureAccountState: () => state, mergeAccountState: (_) async {},
      exportRecords: () async => [], mergeRecords: (_) async {coreMerges++;},
      exportAuxiliaryRecords: () async => [
        for (final record in aPrices.records)
          {'kind': 'aux.ocr-price', 'id': record['key'], ...record},
        {'kind': 'aux.desktop-pet', 'id': 'manifest', 'path': path},
      ],
      mergeAuxiliaryRecords: (records) async {
        for (final record in records.where((r) => r['kind'] == 'aux.ocr-price')) {
          aPrices.addRecord(record);
        }
      },
      captureAssetPaths: () => [path],
      assetExists: (p) async => aAssets.containsKey(p),
      readAsset: (p) async => aAssets[p],
      relayFactory: hub.createClient,
    );
    final browser = PublicPeerSyncService(
      accountId: state.accountId, deviceId: bDevice.id,
      captureAccountState: () => state, mergeAccountState: (_) async {},
      exportRecords: () async => [], mergeRecords: (_) async {coreMerges++;},
      exportAuxiliaryRecords: () async => [
        for (final record in bPrices.records)
          {'kind': 'aux.ocr-price', 'id': record['key'], ...record},
        if (bPet) {'kind': 'aux.desktop-pet', 'id': 'manifest', 'path': path},
      ],
      mergeAuxiliaryRecords: (records) async {
        for (final record in records) {
          if (record['kind'] == 'aux.ocr-price') bPrices.addRecord(record);
          if (record['kind'] == 'aux.desktop-pet') bPet = true;
        }
      },
      captureAssetPaths: () async => [if (bPet) path],
      assetExists: (p) async => bAssets.containsKey(p),
      writeAsset: (p, bytes) async {bAssets[p] = bytes; writes++;},
      readAsset: (p) async => bAssets[p],
      relayFactory: hub.createClient,
    );
    addTearDown(native.dispose);
    addTearDown(browser.dispose);
    await browser.start();
    await native.start();
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while ((!bAssets.containsKey(path) || bPrices.prices['shop'] != 100) &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(bAssets[path], [1, 2, 3]);
    expect(bPrices.prices['shop'], 100.0);
    expect(coreMerges, 0);
    final previousWrites = writes;
    bPrices.addRecord({'key': 'shop', 'price': 180, 'updatedAt': 2});
    browser.requestSync(immediate: true);
    final changed = DateTime.now().add(const Duration(seconds: 2));
    while (aPrices.prices['shop'] != 180 && DateTime.now().isBefore(changed)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(aPrices.prices['shop'], 180.0);
    expect(coreMerges, 0);
    expect(writes, previousWrites);
  });
  test('a requested image arriving after metadata is forwarded without another record edit', () async {
    final hub = _RelayHub();
    final nativeDevice = AccountDevice(id: 'late-native', name: '电脑', platform: 'windows',
      firstSeenAt: DateTime.utc(2026), lastSeenAt: DateTime.utc(2026));
    final webDevice = AccountDevice(id: 'late-web', name: '网页', platform: 'web',
      firstSeenAt: DateTime.utc(2026), lastSeenAt: DateTime.utc(2026));
    final state = _state(devices: {nativeDevice.id: nativeDevice, webDevice.id: webDevice});
    const path = 'assets/theme-backgrounds/late.img';
    final requested = Completer<void>();
    final received = Completer<Uint8List>();
    Uint8List? sourceBytes;
    Uint8List? targetBytes;
    final native = PublicPeerSyncService(
      accountId: state.accountId, deviceId: nativeDevice.id,
      captureAccountState: () => state, mergeAccountState: (_) async {},
      exportRecords: () async => [], mergeRecords: (_) async {},
      captureAssetPaths: () => [path],
      assetExists: (_) async => sourceBytes != null,
      readAsset: (_) async {
        if (!requested.isCompleted) requested.complete();
        return sourceBytes;
      },
      relayFactory: hub.createClient,
      heartbeatInterval: const Duration(milliseconds: 20),
    );
    final web = PublicPeerSyncService(
      accountId: state.accountId, deviceId: webDevice.id,
      captureAccountState: () => state, mergeAccountState: (_) async {},
      exportRecords: () async => [], mergeRecords: (_) async {},
      captureAssetPaths: () => [path],
      assetExists: (_) async => targetBytes != null,
      writeAsset: (_, bytes) async {
        targetBytes = bytes;
        if (!received.isCompleted) received.complete(bytes);
      },
      relayFactory: hub.createClient,
      heartbeatInterval: const Duration(milliseconds: 20),
    );
    addTearDown(native.dispose);
    addTearDown(web.dispose);
    await web.start();
    await native.start();
    await requested.future.timeout(const Duration(seconds: 2));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final traffic = hub.publishCount;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(hub.publishCount, traffic, reason: 'missing originals do not create relay polling');
    sourceBytes = Uint8List.fromList([4, 5, 6]);
    native.notifyAssetAvailabilityChanged();
    expect(await received.future.timeout(const Duration(seconds: 2)), [4, 5, 6]);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    final settled = hub.publishCount;
    native.notifyAssetAvailabilityChanged();
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(hub.publishCount, settled, reason: 'fulfilled request must not resend');
  });
  test('busy peer replies to a new browser after its original send finishes', () async {
    final hub = _RelayHub();
    final phone = AccountDevice(id: 'busy-phone', name: '手机', platform: 'android',
      firstSeenAt: DateTime.utc(2026), lastSeenAt: DateTime.utc(2026));
    final browser = AccountDevice(id: 'busy-web', name: '网页', platform: 'web',
      firstSeenAt: DateTime.utc(2026), lastSeenAt: DateTime.utc(2026));
    final state = _state(devices: {phone.id: phone, browser.id: browser});
    final records = <Map<String, dynamic>>[{'kind': 'settings', 'id': 'app', 'value': 'background'}];
    final entered = Completer<void>();
    final release = Completer<void>();
    final received = Completer<void>();
    var block = false;
    final native = PublicPeerSyncService(
      accountId: state.accountId, deviceId: phone.id,
      captureAccountState: () => state, mergeAccountState: (_) async {},
      exportRecords: () async {
        if (block && !entered.isCompleted) {
          entered.complete();
          await release.future;
        }
        return records;
      },
      mergeRecords: (_) async {}, relayFactory: hub.createClient,
    );
    final webRecords = <Map<String, dynamic>>[];
    final web = PublicPeerSyncService(
      accountId: state.accountId, deviceId: browser.id,
      captureAccountState: () => state, mergeAccountState: (_) async {},
      exportRecords: () async => webRecords,
      mergeRecords: (incoming) async {
        webRecords.addAll(incoming);
        if (!received.isCompleted) received.complete();
      },
      relayFactory: hub.createClient,
    );
    addTearDown(native.dispose);
    addTearDown(web.dispose);
    await native.start();
    block = true;
    native.requestSync(immediate: true);
    await entered.future.timeout(const Duration(seconds: 2));
    await web.start();
    final contactDeadline = DateTime.now().add(const Duration(seconds: 2));
    while (native.lastPeerResponseAt == null && DateTime.now().isBefore(contactDeadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(native.lastPeerResponseAt, isNotNull);
    // Let the inbound handler reach the queued reply while the send is blocked.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    release.complete();
    await received.future.timeout(const Duration(seconds: 2));
    expect(webRecords, records);
    expect(web.lastPeerResponseAt, isNotNull);
  });

  test('authenticated merge failure is visible and explicit reconciliation repairs it', () async {
    final hub = _RelayHub();
    final phone = AccountDevice(id: 'failure-phone', name: '手机', platform: 'android',
      firstSeenAt: DateTime.utc(2026), lastSeenAt: DateTime.utc(2026));
    final browser = AccountDevice(id: 'failure-web', name: '网页', platform: 'web',
      firstSeenAt: DateTime.utc(2026), lastSeenAt: DateTime.utc(2026));
    final state = _state(devices: {phone.id: phone, browser.id: browser});
    final records = <Map<String, dynamic>>[{'kind': 'settings', 'id': 'app', 'value': 'background'}];
    final webRecords = <Map<String, dynamic>>[];
    var fail = true;
    final native = PublicPeerSyncService(
      accountId: state.accountId, deviceId: phone.id,
      captureAccountState: () => state, mergeAccountState: (_) async {},
      exportRecords: () async => records, mergeRecords: (_) async {},
      relayFactory: hub.createClient,
    );
    final web = PublicPeerSyncService(
      accountId: state.accountId, deviceId: browser.id,
      captureAccountState: () => state, mergeAccountState: (_) async {},
      exportRecords: () async => webRecords,
      mergeRecords: (incoming) async {
        if (fail) throw StateError('背景设置写入失败');
        webRecords.addAll(incoming);
      },
      relayFactory: hub.createClient,
    );
    addTearDown(native.dispose);
    addTearDown(web.dispose);
    await native.start();
    await web.start();
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (web.lastError == null && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(web.lastError, contains('背景设置写入失败'));
    expect(web.lastPeerResponseAt, isNotNull);
    expect(webRecords, isEmpty);
    fail = false;
    web.requestReconciliation();
    final repaired = DateTime.now().add(const Duration(seconds: 2));
    while ((webRecords.isEmpty || web.lastError != null) &&
        DateTime.now().isBefore(repaired)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(webRecords, records);
    expect(web.lastError, isNull);
  });
  test('browser recovers a dropped background chunk even before its UI lists the asset', () async {
    final hub = _RelayHub();
    final phone = AccountDevice(id: 'theme-phone', name: '手机', platform: 'android',
      firstSeenAt: DateTime.utc(2026), lastSeenAt: DateTime.utc(2026));
    final browser = AccountDevice(id: 'theme-web', name: '网页', platform: 'web',
      firstSeenAt: DateTime.utc(2026), lastSeenAt: DateTime.utc(2026));
    final state = _state(devices: {phone.id: phone, browser.id: browser});
    final engine = SyncMergeEngine();
    const path = 'assets/theme-backgrounds/mobile.img';
    final record = SyncRecord.bootstrap(kind: SyncEntityKind.settings, id: 'app',
      values: {'id': 'app', 'imageTheme': {
        'appearanceMode': 'image', 'imageBackgroundMode': 'glass',
        'imageFontColorValue': 0xFFABCDEF, 'asset': null,
      }, 'imageThemeMobileAsset': {'asset': {
        'path': path, 'name': 'mobile.png', 'sizeBytes': 40000,
      }}}, deviceId: phone.id).copyWith(accountId: state.accountId);
    SyncRecord? browserRecord;
    final images = <String, Uint8List>{};
    final received = Completer<void>();
    final imageBytes = Uint8List(40000)..fillRange(0, 40000, 7);
    hub.dropNextMultiFrameChunk = true;
    final nativeService = PublicPeerSyncService(
      accountId: state.accountId, deviceId: phone.id,
      captureAccountState: () => state, mergeAccountState: (_) async {},
      exportRecords: () async => [record.toJson()], mergeRecords: (_) async {},
      captureAssetPaths: () => [path], assetExists: (p) async => p == path,
      readAsset: (p) async => p == path ? imageBytes : null,
      relayFactory: hub.createClient,
      heartbeatInterval: const Duration(milliseconds: 20),
    );
    final browserService = PublicPeerSyncService(
      accountId: state.accountId, deviceId: browser.id,
      captureAccountState: () => state, mergeAccountState: (_) async {},
      exportRecords: () async => [if (browserRecord != null) browserRecord!.toJson()],
      mergeRecords: (incoming) async {
        for (final raw in incoming) {
          final next = SyncRecord.decode(jsonEncode(raw));
          browserRecord = browserRecord == null ? next : engine.merge(browserRecord!, next);
        }
      },
      assetRetryDelay: const Duration(milliseconds: 150),
      captureAssetPaths: () => const <String>[],
      assetExists: (p) async => images.containsKey(p),
      writeAsset: (p, bytes) async {
        images[p] = bytes;
        if (p == path && !received.isCompleted) received.complete();
      },
      relayFactory: hub.createClient,
      heartbeatInterval: const Duration(milliseconds: 20),
    );
    addTearDown(nativeService.dispose);
    addTearDown(browserService.dispose);
    await nativeService.start();
    await browserService.start();
    await received.future.timeout(const Duration(seconds: 3));
    expect(hub.droppedMultiFrameChunks, 1);
    expect(images[path], imageBytes);
    expect(engine.materialize(browserRecord!)?['imageThemeMobileAsset'],
      engine.materialize(record)?['imageThemeMobileAsset']);
  });

  test('native fallback exchanges the real background record and image once when direct transport fails', () async {
    final hub = _RelayHub();
    final phone = AccountDevice(id: 'fallback-phone', name: '手机', platform: 'android',
      firstSeenAt: DateTime.utc(2026), lastSeenAt: DateTime.utc(2026));
    final pc = AccountDevice(id: 'fallback-pc', name: '电脑', platform: 'windows',
      firstSeenAt: DateTime.utc(2026), lastSeenAt: DateTime.utc(2026));
    final state = _state(devices: {phone.id: phone, pc.id: pc});
    final engine = SyncMergeEngine();
    const oldPath = 'assets/theme-backgrounds/old.img';
    const newPath = 'assets/theme-backgrounds/new.img';
    Map<String, dynamic> values(String path) => {
      'id': 'app',
      'imageTheme': {
        'appearanceMode': 'image', 'imageBackgroundMode': 'cover',
        'imageFitMode': 'fill', 'imageFontColorValue': 0xFFABCDEF,
        'asset': {'path': path, 'name': 'background.png', 'sizeBytes': 3},
      },
    };
    final seed = SyncRecord.bootstrap(kind: SyncEntityKind.settings, id: 'app',
      values: values(oldPath), deviceId: pc.id).copyWith(accountId: state.accountId);
    var phoneRecord = seed;
    final pcRecord = engine.applyLocalSnapshot(record: seed,
      previousValues: values(oldPath), nextValues: values(newPath), deviceId: pc.id);
    var useFallback = false;
    final images = <String, Uint8List>{oldPath: Uint8List.fromList([1, 2, 3])};
    final received = Completer<void>();
    String currentPath() {
      final settings = engine.materialize(phoneRecord)!;
      return ((settings['imageTheme'] as Map)['asset'] as Map)['path'] as String;
    }
    final phoneService = PublicPeerSyncService(
      accountId: state.accountId, deviceId: phone.id,
      captureAccountState: () => state, mergeAccountState: (_) async {},
      exportRecords: () async => [phoneRecord.toJson()],
      mergeRecords: (incoming) async {
        for (final record in incoming) {
          phoneRecord = engine.merge(phoneRecord, SyncRecord.decode(jsonEncode(record)));
        }
      },
      captureAssetPaths: () => [currentPath()],
      assetExists: (path) async => images.containsKey(path),
      readAsset: (path) async => images[path],
      writeAsset: (path, bytes) async {
        images[path] = bytes;
        if (path == newPath && !received.isCompleted) received.complete();
      },
      shouldTargetDevice: (_) => useFallback, relayFactory: hub.createClient,
      heartbeatInterval: const Duration(milliseconds: 20),
    );
    final pcService = PublicPeerSyncService(
      accountId: state.accountId, deviceId: pc.id,
      captureAccountState: () => state, mergeAccountState: (_) async {},
      exportRecords: () async => [pcRecord.toJson()],
      mergeRecords: (_) async {},
      captureAssetPaths: () => [newPath],
      assetExists: (path) async => path == newPath,
      readAsset: (path) async => path == newPath ? Uint8List.fromList([4, 5, 6]) : null,
      shouldTargetDevice: (_) => false, relayFactory: hub.createClient,
      heartbeatInterval: const Duration(milliseconds: 20),
    );
    addTearDown(phoneService.dispose);
    addTearDown(pcService.dispose);
    await phoneService.start();
    await pcService.start();
    expect(hub.publishCount, 0);
    useFallback = true;
    phoneService.notifyTargetsChanged();
    await received.future.timeout(const Duration(seconds: 3));
    expect(currentPath(), newPath);
    expect(images[newPath], [4, 5, 6]);
    expect(phoneRecord.conflicts, isEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    final settled = hub.publishCount;
    for (var i = 0; i < 5; i++) {
      phoneService.notifyTargetsChanged();
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    expect(hub.publishCount, settled, reason: 'unchanged direct status must not cause relay polling');
  });
}

AccountSyncState _state({
  required Map<String, AccountDevice> devices,
}) {
  return AccountSyncState(
    accountId: 'account-1',
    accountName: '雪饼',
    password: 'test-password',
    accountNameUpdatedAt: DateTime.utc(2026, 1, 1),
    passwordUpdatedAt: DateTime.utc(2026, 1, 1),
    devices: devices,
    revocations: const <String, DeviceRevocation>{},
  );
}

class _RelayHub {
  int publishCount = 0;
  bool dropMessages = false;
  bool dropNextMultiFrameChunk = false;
  int droppedMultiFrameChunks = 0;

  final Map<String, Set<_FakeRelayClient>> _listeners =
      <String, Set<_FakeRelayClient>>{};

  PublicRelayClient createClient(String clientId) {
    return _FakeRelayClient(clientId: clientId, hub: this);
  }

  void subscribe(String topic, _FakeRelayClient client) {
    _listeners.putIfAbsent(topic, () => <_FakeRelayClient>{}).add(client);
  }

  void unsubscribe(String? topic, _FakeRelayClient client) {
    if (topic == null) return;
    final listeners = _listeners[topic];
    listeners?.remove(client);
    if (listeners?.isEmpty ?? false) {
      _listeners.remove(topic);
    }
  }

  void publish(
    _FakeRelayClient sender,
    String topic,
    String payload,
  ) {
    publishCount += 1;
    if (dropMessages) return;
    if (dropNextMultiFrameChunk) {
      final frame = jsonDecode(payload);
      if (frame is Map && frame['total'] is int &&
          (frame['total'] as int) > 1 && frame['index'] == 1) {
        dropNextMultiFrameChunk = false;
        droppedMultiFrameChunks++;
        return;
      }
    }
    final targets = List<_FakeRelayClient>.from(
      _listeners[topic] ?? const <_FakeRelayClient>{},
    );
    for (final target in targets) {
      if (identical(target, sender)) continue;
      target.emit(PublicRelayMessage(topic: topic, payload: payload));
    }
  }
}

class _FakeRelayClient extends PublicRelayClient {
  _FakeRelayClient({
    required super.clientId,
    required this.hub,
  });

  final _RelayHub hub;
  final StreamController<PublicRelayMessage> _controller =
      StreamController<PublicRelayMessage>.broadcast();

  String? _topic;
  bool _connected = false;

  @override
  Stream<PublicRelayMessage> get messages => _controller.stream;

  @override
  bool get connected => _connected;

  @override
  Future<void> connect(Iterable<String> topics) async {
    final values = topics.toList(growable: false);
    if (values.length != 1) {
      throw StateError('test relay requires one topic');
    }
    await disconnect();
    _topic = values.single;
    _connected = true;
    hub.subscribe(_topic!, this);
  }

  @override
  void publish(String topic, String payload) {
    if (!_connected) throw StateError('test relay is disconnected');
    hub.publish(this, topic, payload);
  }

  void emit(PublicRelayMessage message) {
    if (!_controller.isClosed) _controller.add(message);
  }

  @override
  Future<void> disconnect() async {
    hub.unsubscribe(_topic, this);
    _topic = null;
    _connected = false;
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    await _controller.close();
  }
}
