import 'dart:async';

import 'package:flutter_app/core/sync/sync_merge_engine.dart';
import 'package:flutter_app/core/sync/sync_models.dart';
import 'package:flutter_app/core/sync/sync_workspace_engine.dart';
import 'package:flutter_app/features/focus/state/focus_store.dart';
import 'package:flutter_app/features/orders/data/node_presets.dart';
import 'package:flutter_app/features/orders/domain/queue_order.dart';
import 'package:flutter_app/features/orders/state/order_store.dart';
import 'package:flutter_app/features/products/state/product_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final asyncStorage in [false, true]) {
    test('reconcile preserves late local node, archive and deletion edits '
        '(async storage: $asyncStorage)', () async {
      final orders = OrderStore();
      final products = ProductStore();
      final presets = NodePresetStore();
      final focus = FocusStore();
      addTearDown(orders.dispose);
      addTearDown(products.dispose);
      addTearDown(presets.dispose);
      addTearDown(focus.dispose);
      final merge = SyncMergeEngine();
      final workspace = SyncWorkspaceEngine(
        orderStore: orders,
        productStore: products,
        nodePresetStore: presets,
        focusStore: focus,
        captureSettings: () => {'id': 'app'},
        applySettings: (_) async {},
        mergeEngine: merge,
      );
      final nodes = defaultNodePreset.nodes;
      QueueOrder order(String id) => QueueOrder(
        id: id,
        platform: CommissionPlatform.mihuashi,
        title: id,
        clientName: '单主',
        deadline: null,
        nodePresetId: defaultNodePreset.id,
        nodePresetSnapshot: defaultNodePreset,
        currentNodeId: nodes.first.id,
      );
      const kind = SyncEntityKind.order;
      for (final id in ['advance', 'archive', 'delete']) {
        orders.addOrder(order(id));
      }
      final baseline = workspace.captureEntities();
      final seen = {
        for (final entry in baseline[kind]!.entries)
          entry.key: SyncRecord.bootstrap(
            kind: kind,
            id: entry.key,
            values: entry.value,
            deviceId: 'local',
          ).copyWith(accountId: 'account'),
      };
      final records = Map<String, SyncRecord>.of(seen);
      final writes = <String>[];
      var madeSecondEdit = false;
      FutureOr<void> writeRecord(SyncRecord record) {
        writes.add(record.id);
        if (!madeSecondEdit) {
          madeSecondEdit = true;
          // These changes occur after the delta snapshot was captured but
          // before the stale remote records are applied.
          orders.archiveAsSettled('archive');
          orders.deleteOrder('delete');
          orders.advanceOrder('advance');
        }
        if (asyncStorage) return Future<void>.value();
      }
      Future<String?> reconcile() => workspace.reconcileEntityRecords(
        accountId: 'account',
        deviceId: 'local',
        kind: kind,
        records: records,
        localBaseline: baseline,
        recordBaseline: seen,
        preserveLocal: true,
        readCurrent: (id) => records[id],
        writeRecord: writeRecord,
      );

      // A stale remote snapshot was already read; a local click now arrives.
      orders.advanceOrder('advance');
      await reconcile();
      expect(orders.byId('advance').currentNodeId, nodes[2].id);
      expect(orders.byId('archive').isArchived, isTrue);
      expect(orders.byId('archive').settledAt, isNotNull);
      expect(orders.contains('delete'), isFalse);
      expect(merge.materialize(records['advance']!)!['currentNodeId'], nodes[2].id);
      expect(merge.materialize(records['archive']!)!['isArchived'], isTrue);
      expect(merge.materialize(records['delete']!), isNull);
      expect(syncJsonEquals(baseline[kind], workspace.captureOrders()), isTrue);
      final writesBeforeIdle = writes.length;
      await reconcile();
      expect(writes.length, writesBeforeIdle);

      // Real user-initiated restoration/rollback remains legal.
      orders.restoreArchivedOrder('archive');
      orders.updateOrder(orders.byId('advance').copyWith(currentNodeId: nodes.first.id));
      await reconcile();
      expect(orders.byId('archive').isArchived, isFalse);
      expect(orders.byId('advance').currentNodeId, nodes.first.id);
      expect(merge.materialize(records['archive']!)!['isArchived'], isFalse);
      expect(merge.materialize(records['advance']!)!['currentNodeId'], nodes.first.id);
    });
  }

  test('local edit after business store apply is not absorbed into its baseline', () async {
    final orders = OrderStore();
    final products = ProductStore();
    final presets = NodePresetStore();
    final focus = FocusStore();
    addTearDown(orders.dispose);
    addTearDown(products.dispose);
    addTearDown(presets.dispose);
    addTearDown(focus.dispose);
    final merge = SyncMergeEngine();
    final workspace = SyncWorkspaceEngine(
      orderStore: orders,
      productStore: products,
      nodePresetStore: presets,
      focusStore: focus,
      captureSettings: () => {'id': 'app'},
      applySettings: (_) async {},
      mergeEngine: merge,
    );
    orders.addOrder(QueueOrder(
      id: 'late',
      platform: CommissionPlatform.mihuashi,
      title: 'late',
      clientName: '单主',
      deadline: null,
      nodePresetId: defaultNodePreset.id,
      nodePresetSnapshot: defaultNodePreset,
      currentNodeId: defaultNodePreset.nodes.first.id,
    ));
    const kind = SyncEntityKind.order;
    final baseline = workspace.captureEntities();
    final record = SyncRecord.bootstrap(
      kind: kind,
      id: 'late',
      values: baseline[kind]!['late']!,
      deviceId: 'local',
    ).copyWith(accountId: 'account');
    final records = {'late': record};
    final seen = {'late': record};
    final applying = workspace.reconcileEntityRecords(
      accountId: 'account',
      deviceId: 'local',
      kind: kind,
      records: records,
      localBaseline: baseline,
      recordBaseline: seen,
      preserveLocal: true,
      readCurrent: (id) => records[id],
      writeRecord: (_) => fail('no local changes before application'),
    );
    orders.archiveAsSettled('late');
    await applying;
    expect(baseline[kind]!['late']!['isArchived'], isFalse);
    expect(orders.byId('late').isArchived, isTrue);
  });
}
