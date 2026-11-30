import 'order_deadline_status.dart';
import 'queue_order.dart';

class OrderDashboard {
  OrderDashboard(Iterable<QueueOrder> orders, DateTime now) {
    final today = now.toLocal();
    days = List.generate(
      7,
      (index) => DateTime(today.year, today.month, today.day - 6 + index),
    );
    dailyCompleted = List.filled(7, 0);
    for (final order in orders) {
      total++;
      if (order.isArchived &&
          order.archiveOutcome == OrderArchiveOutcome.terminated) {
        terminated++;
        continue;
      }
      if (order.isCompleted) {
        completed++;
        final date = order.completedAt!.toLocal();
        final day = days.indexWhere((value) =>
            value.year == date.year &&
            value.month == date.month &&
            value.day == date.day);
        if (day >= 0) dailyCompleted[day]++;
        continue;
      }
      if (order.isArchived) {
        otherArchived++;
        continue;
      }
      if (order.currentNodeId == notStartedNodeId) {
        notStarted++;
      } else {
        inProgress++;
        final name = order.nodePresetSnapshot.nodes.isEmpty
            ? '其他节点'
            : order.currentNode.name;
        nodes.update(name, (count) => count + 1, ifAbsent: () => 1);
      }
      if (orderDeadlineStatus(order, now).overdue) overdue++;
      if (order.deadline != null) upcoming.add(order);
    }
    upcoming.sort((a, b) {
      final byDeadline = a.deadline!.compareTo(b.deadline!);
      return byDeadline != 0 ? byDeadline : a.id.compareTo(b.id);
    });
  }

  int total = 0;
  int notStarted = 0;
  int inProgress = 0;
  int completed = 0;
  int overdue = 0;
  int terminated = 0;
  int otherArchived = 0;
  final nodes = <String, int>{};
  final upcoming = <QueueOrder>[];
  late final List<DateTime> days;
  late final List<int> dailyCompleted;
}
