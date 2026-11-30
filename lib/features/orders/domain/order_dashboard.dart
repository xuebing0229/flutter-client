import 'order_deadline_status.dart';
import 'queue_order.dart';

class OrderDashboard {
  OrderDashboard(
    Iterable<QueueOrder> orders,
    DateTime now, {
    required int rangeHours,
  }) {
    final end = now.add(Duration(hours: rangeHours));
    for (final order in orders) {
      if (order.isArchived) continue;
      total++;
      if (order.hasStarted) {
        inProgress++;
      } else {
        notStarted++;
      }
      if (order.isCompleted) continue;
      final deadline = order.deadline;
      if (deadline == null) continue;
      if (orderDeadlineStatus(order, now).overdue) {
        overdue++;
      } else if (!deadline.isAfter(end)) {
        upcoming.add(order);
      }
    }
    upcoming.sort((a, b) {
      final result = a.deadline!.compareTo(b.deadline!);
      return result == 0 ? a.id.compareTo(b.id) : result;
    });
  }

  int total = 0;
  int notStarted = 0;
  int inProgress = 0;
  int overdue = 0;
  final upcoming = <QueueOrder>[];
}
