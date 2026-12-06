@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:convert';

import 'package:flutter_app/core/portability/app_backup_data.dart';
import 'package:flutter_app/core/sync/sync_coordinator_web.dart';
import 'package:flutter_app/core/sync/sync_models.dart';
import 'package:flutter_app/core/sync/sync_merge_engine.dart';
import 'package:flutter_app/core/web/web_platform_bridge.dart';
import 'package:flutter_app/features/focus/state/focus_store.dart';
import 'package:flutter_app/features/orders/data/node_presets.dart';
import 'package:flutter_app/features/orders/state/order_store.dart';
import 'package:flutter_app/features/orders/domain/queue_order.dart';
import 'package:flutter_app/features/products/state/product_store.dart';
import 'package:flutter_test/flutter_test.dart';

// Flutter's generated browser-test page does not load the application's
// pwa_platform_bridge.js. Bind its three storage entry points to real browser
// localStorage so the production Dart bridge and persistence are exercised.
@JS('localStorage')
external _BrowserStorage get _localStorage;

extension type _BrowserStorage(JSObject _) implements JSObject {
  external JSString? getItem(JSString key);
  external void setItem(JSString key, JSString value);
  external void removeItem(JSString key);
}

@JS('adventurersGuildStorageGet')
external set _storageGetCallback(JSFunction callback);
@JS('adventurersGuildStorageSet')
external set _storageSetCallback(JSFunction callback);
@JS('adventurersGuildStorageRemove')
external set _storageRemoveCallback(JSFunction callback);

void main() {
  setUpAll(() {
    _storageGetCallback = ((JSString key) => _localStorage.getItem(key)).toJS;
    _storageSetCallback = ((JSString key, JSString value) {
      _localStorage.setItem(key, value);
    }).toJS;
    _storageRemoveCallback = ((JSString key) {
      _localStorage.removeItem(key);
    }).toJS;
  });

  test('browser retries a durable remote setting after its first apply failed', () async {
    const accountId = 'account-retry-remote-settings';
    final orders = OrderStore();
    final products = ProductStore();
    final presets = NodePresetStore();
    final focus = FocusStore();
    var settings = <String, dynamic>{'id': 'app', 'themeMode': 'light'};
    var failApply = false;
    final coordinator = SyncCoordinator.web(
      accountId: accountId, deviceId: 'browser',
      orderStore: orders, productStore: products, nodePresetStore: presets,
      focusStore: focus, captureSettings: () => settings,
      applySettings: (incoming) async {
        if (failApply) throw StateError('模拟本机写入失败');
        settings = Map<String, dynamic>.of(incoming);
      },
    );
    addTearDown(() {
      coordinator.dispose();
      orders.dispose(); products.dispose(); presets.dispose(); focus.dispose();
      webStorageRemove('adventurers-guild.web.sync-records.v1.$accountId');
    });
    await coordinator.initialize();
    final local = (await coordinator.exportPeerRecords()).singleWhere((r) => r['kind'] == 'settings');
    final record = SyncRecord.decode(jsonEncode(local));
    final edited = SyncMergeEngine().applyLocalSnapshot(
      record: record, previousValues: settings, nextValues: {...settings, 'themeMode': 'dark'},
      deviceId: 'phone',
    );
    failApply = true;
    await expectLater(coordinator.mergePeerRecords([edited.toJson()]), throwsStateError);
    expect(settings['themeMode'], 'light');
    failApply = false;
    await coordinator.exportPeerRecords();
    expect(settings['themeMode'], 'dark');
    expect(coordinator.lastError, isNull);
  });

  test('archiving during remote settings apply remains a pending local edit', () async {
    const accountId = 'account-archive-during-remote-apply';
    final orders = OrderStore();
    final products = ProductStore();
    final presets = NodePresetStore();
    final focus = FocusStore();
    final entered = Completer<void>();
    final release = Completer<void>();
    var settings = <String, dynamic>{'id': 'app', 'themeMode': 'light'};
    final coordinator = SyncCoordinator.web(
      accountId: accountId,
      deviceId: 'browser',
      orderStore: orders,
      productStore: products,
      nodePresetStore: presets,
      focusStore: focus,
      captureSettings: () => Map<String, dynamic>.of(settings),
      applySettings: (incoming) async {
        if (incoming['themeMode'] == 'dark') {
          entered.complete();
          await release.future;
        }
        settings = Map<String, dynamic>.of(incoming);
      },
    );
    addTearDown(() {
      coordinator.dispose();
      orders.dispose();
      products.dispose();
      presets.dispose();
      focus.dispose();
      webStorageRemove('adventurers-guild.web.sync-records.v1.$accountId');
    });
    orders.addOrder(QueueOrder(
      id: 'archive-race',
      platform: CommissionPlatform.mihuashi,
      title: '归档并发',
      clientName: '单主',
      deadline: null,
      nodePresetId: defaultNodePreset.id,
      nodePresetSnapshot: defaultNodePreset,
      currentNodeId: defaultNodePreset.nodes.first.id,
    ));
    await coordinator.initialize();
    final initial = await coordinator.exportPeerRecords();
    final record = SyncRecord.decode(jsonEncode(
      initial.singleWhere((r) => r['kind'] == 'settings'),
    ));
    final remote = SyncMergeEngine().applyLocalSnapshot(
      record: record,
      previousValues: settings,
      nextValues: {...settings, 'themeMode': 'dark'},
      deviceId: 'phone',
    );

    final incoming = coordinator.mergePeerRecords([remote.toJson()]);
    await entered.future;
    orders.archiveAsSettled('archive-race');
    release.complete();
    await incoming;

    final exported = await coordinator.exportPeerRecords();
    final archived = SyncRecord.decode(jsonEncode(
      exported.singleWhere((r) => r['id'] == 'archive-race'),
    ));
    expect(orders.byId('archive-race').isArchived, isTrue);
    expect(SyncMergeEngine().materialize(archived)!['isArchived'], isTrue);
    await coordinator.mergePeerRecords(initial);
    expect(orders.byId('archive-race').isArchived, isTrue);
  });

  test('browser pause keeps local edits and shared restore rolls back on failure',
      () async {
    const accountId = 'account-workspace-browser-test';
    const recordsKey = 'adventurers-guild.web.sync-records.v1.$accountId';
    const pauseKey = 'adventurers-guild.web.sync-paused.v1.$accountId';
    webStorageRemove(recordsKey);
    webStorageRemove(pauseKey);
    final orders = OrderStore();
    final products = ProductStore();
    final presets = NodePresetStore();
    final focus = FocusStore();
    var settings = <String, dynamic>{'id': 'app', 'themeMode': 'light'};
    SyncCoordinator makeCoordinator() => SyncCoordinator.web(
      accountId: accountId, deviceId: 'browser-device',
      orderStore: orders, productStore: products,
      nodePresetStore: presets, focusStore: focus,
      captureSettings: () => Map<String, dynamic>.of(settings),
      applySettings: (incoming) async {
        settings = Map<String, dynamic>.of(incoming);
      },
    );
    var coordinator = makeCoordinator();
    addTearDown(() {
      coordinator.dispose();
      orders.dispose();
      products.dispose();
      presets.dispose();
      focus.dispose();
      webStorageRemove(recordsKey);
      webStorageRemove(pauseKey);
    });

    await coordinator.initialize();
    expect(coordinator.initialized, isTrue, reason: coordinator.lastError);
    AppBackupData snapshot() => AppBackupData.capture(
      orderStore: orders, productStore: products, nodePresetStore: presets,
      focusStore: focus, settings: settings,
      syncRecords: coordinator.portableRecordsSnapshot,
    );
    final initial = snapshot();
    await coordinator.setSyncPaused(true);
    final session = focus.start();
    settings = <String, dynamic>{'id': 'app', 'themeMode': 'dark'};
    coordinator.notifySettingsChanged();
    await coordinator.flushNow();
    final editedRecords = coordinator.portableRecordsSnapshot;
    expect(editedRecords.length, greaterThan(initial.syncRecords!.length));
    expect(coordinator.syncPaused, isTrue);
    expect(webStorageGet(pauseKey), '1');

    var restoredAssets = false;
    await expectLater(
      coordinator.restorePortableBackupForCurrentWorkspace(
        backup: initial,
        commitAssets: () async {},
        rollbackAssets: () async { restoredAssets = true; },
        applyWorkspace: () async {
          initial.restoreInto(
            orderStore: orders, productStore: products,
            nodePresetStore: presets, focusStore: focus,
          );
          settings = Map<String, dynamic>.of(initial.settings);
        },
        commitWorkspaceSnapshot: () async {
          throw StateError('simulated browser storage failure');
        },
      ),
      throwsStateError,
    );
    expect(restoredAssets, isTrue);
    expect(focus.activeSession?.id, session.id);
    expect(coordinator.portableRecordsSnapshot, editedRecords);
    expect(settings['themeMode'], 'dark');

    // A fresh coordinator must read the rolled-back history from storage,
    // rather than relying on the in-memory state of the failed transaction.
    coordinator.dispose();
    settings = <String, dynamic>{'id': 'app', 'themeMode': 'light'};
    coordinator = makeCoordinator();
    await coordinator.initialize();
    expect(coordinator.initialized, isTrue, reason: coordinator.lastError);
    expect(coordinator.syncPaused, isTrue);
    expect(focus.activeSession?.id, session.id);
    expect(settings['themeMode'], 'dark');
    expect(coordinator.portableRecordsSnapshot, editedRecords);

    await coordinator.restorePortableBackupForCurrentWorkspace(
      backup: initial,
      commitAssets: () async {},
      rollbackAssets: () async => fail('unexpected rollback'),
      applyWorkspace: () async {
        initial.restoreInto(orderStore: orders, productStore: products,
            nodePresetStore: presets, focusStore: focus);
        settings = Map<String, dynamic>.of(initial.settings);
      },
      commitWorkspaceSnapshot: () async {},
    );
    expect(focus.activeSession, isNull);
    expect(settings['themeMode'], 'light');
    expect(coordinator.syncPaused, isTrue);
    coordinator.dispose();
    coordinator = makeCoordinator();
    await coordinator.initialize();
    expect(coordinator.initialized, isTrue, reason: coordinator.lastError);
    expect(coordinator.syncPaused, isTrue);
    await coordinator.setSyncPaused(false);
    expect(webStorageGet(pauseKey), '0');
  });
}
