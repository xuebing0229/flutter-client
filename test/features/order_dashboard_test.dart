import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/features/orders/domain/order_dashboard.dart';
import 'package:flutter_app/features/orders/domain/queue_order.dart';

const preset = NodePreset(
  id: 'preset',
  name: '测试',
  nodes: [
    NodeDefinition(
      id: 'sketch',
      name: '草稿',
      iconKey: 'edit',
      colorValue: 0xFF888888,
      progressPercent: 30,
    ),
  ],
);

QueueOrder makeOrder(
  String id, {
  DateTime? deadline,
  String node = notStartedNodeId,
  DateTime? completed,
  bool archived = false,
  OrderArchiveOutcome? outcome,
}) =>
    QueueOrder(
      id: id,
      platform: CommissionPlatform.offline,
      title: id,
      clientName: '',
      deadline: deadline,
      nodePresetId: preset.id,
      nodePresetSnapshot: preset,
      currentNodeId: node,
      completedAt: completed,
      isArchived: archived,
      archiveOutcome: outcome,
    );

void main() {
  test('classifies orders and excludes terminated orders from completions', () {
    final now = DateTime(2026, 11, 30, 12);
    final dashboard = OrderDashboard([
      makeOrder('later', deadline: now.add(const Duration(days: 1))),
      makeOrder('overdue',
          node: 'sketch', deadline: now.subtract(const Duration(minutes: 1))),
      makeOrder('done', completed: now, archived: true,
          outcome: OrderArchiveOutcome.successful),
      makeOrder('terminated', completed: now, archived: true,
          outcome: OrderArchiveOutcome.terminated),
      makeOrder('no-deadline'),
      makeOrder('old', completed: DateTime(2026, 11, 20)),
    ], now);
    expect(dashboard.total, 6);
    expect(dashboard.notStarted, 2);
    expect(dashboard.inProgress, 1);
    expect(dashboard.completed, 2);
    expect(dashboard.terminated, 1);
    expect(dashboard.overdue, 1);
    expect(dashboard.nodes, {'草稿': 1});
    expect(dashboard.upcoming.map((order) => order.id), ['overdue', 'later']);
    expect(dashboard.dailyCompleted, [0, 0, 0, 0, 0, 0, 1]);
  });

  test('empty data and exact deadline are handled', () {
    final now = DateTime(2026, 11, 30, 12);
    final empty = OrderDashboard([], now);
    expect(empty.total, 0);
    expect(empty.dailyCompleted, List.filled(7, 0));
    final exact = OrderDashboard([makeOrder('now', deadline: now)], now);
    expect(exact.overdue, 0);
    expect(exact.upcoming.length, 1);
  });
}
