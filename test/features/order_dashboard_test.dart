import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/features/orders/domain/order_dashboard.dart';
import 'package:flutter_app/features/orders/domain/queue_order.dart';
import 'package:flutter_app/features/orders/state/order_store.dart';
import 'package:flutter_app/core/sync/sync_entity_codec.dart';

const preset = NodePreset(id: 'p', name: '测试', nodes: [
  NodeDefinition(id: 'sketch', name: '草稿', iconKey: 'edit',
    colorValue: 0xFF888888, progressPercent: 0),
  NodeDefinition(id: 'line', name: '线稿', iconKey: 'edit',
    colorValue: 0xFF888888, progressPercent: 50),
]);

QueueOrder order(String id, {DateTime? deadline, String node = 'sketch',
  int progress = 0, bool archived = false, DateTime? completed}) =>
    QueueOrder(id: id, platform: CommissionPlatform.offline, title: id,
      clientName: '', deadline: deadline, nodePresetId: preset.id,
      nodePresetSnapshot: preset, currentNodeId: node,
      currentNodeProgress: progress, isArchived: archived, completedAt: completed);

void main() {
  test('active orders only, default first node not started, ranges and overdue', () {
    final now = DateTime(2026, 11, 30, 12);
    final orders = [
      order('first', deadline: now.add(const Duration(hours: 24))),
      order('second', deadline: now.add(const Duration(days: 3)), node: 'line'),
      order('late', deadline: now.subtract(const Duration(minutes: 1))),
      order('old', archived: true, completed: now),
      order('delivered', completed: now, deadline: now.subtract(const Duration(days: 1))),
      order('unset'),
    ];
    final data = OrderDashboard(orders, now, rangeHours: 24);
    expect(data.total, 5);
    expect(data.notStarted, 3);
    expect(data.inProgress, 2);
    expect(data.overdue, 1);
    expect(data.upcoming.map((item) => item.id), ['first']);
    expect(OrderDashboard(orders, now, rangeHours: 168).upcoming.map((item) => item.id),
        ['first', 'second']);
  });

  test('progress remains started when reset to zero and survives serialization', () {
    final store = OrderStore()..addOrder(order('first'));
    expect(store.byId('first').hasStarted, false);
    store.adjustCurrentNodeProgress('first', 10);
    store.adjustCurrentNodeProgress('first', -10);
    final updated = store.byId('first');
    expect(updated.currentNodeProgress, 0);
    expect(updated.hasStarted, true);
    expect(SyncEntityCodec.orderFromFields(SyncEntityCodec.orderToFields(updated)).hasStarted, true);
    store.dispose();
  });
}
