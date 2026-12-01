@TestOn('browser')
library;

import 'package:flutter_app/core/portability/app_backup_data.dart';
import 'package:flutter_app/core/sync/sync_coordinator_web.dart';
import 'package:flutter_app/core/web/web_platform_bridge.dart';
import 'package:flutter_app/features/focus/state/focus_store.dart';
import 'package:flutter_app/features/orders/data/node_presets.dart';
import 'package:flutter_app/features/orders/state/order_store.dart';
import 'package:flutter_app/features/products/state/product_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
