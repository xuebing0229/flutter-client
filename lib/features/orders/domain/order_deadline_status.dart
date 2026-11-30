import 'queue_order.dart';

OrderDeadlineStatus orderDeadlineStatus(QueueOrder order, DateTime now) {
  if (order.isCompleted) {
    return const OrderDeadlineStatus(
      label: '已交稿',
      overdue: false,
      within24Hours: false,
    );
  }

  final deadline = order.deadline;
  if (deadline == null) {
    return const OrderDeadlineStatus(
      label: '未定稿期',
      overdue: false,
      within24Hours: false,
    );
  }

  final raw = deadline.difference(now);
  final overdue = raw.isNegative;
  final duration = raw.abs();

  return OrderDeadlineStatus(
    label: overdue
        ? '已逾期 ${_formatRemaining(duration)}'
        : '剩余 ${_formatRemaining(duration)}',
    overdue: overdue,
    within24Hours: !overdue && duration <= const Duration(hours: 24),
  );
}

String _formatRemaining(Duration duration) {
  if (duration > const Duration(hours: 24)) {
    final days = duration.inDays;
    final hours = duration.inHours.remainder(24);
    return '$days天$hours小时';
  }

  if (duration >= const Duration(hours: 1)) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    return '$hours小时$minutes分';
  }

  final minutes = (duration.inSeconds / 60).ceil().clamp(1, 59);
  return '$minutes分';
}

class OrderDeadlineStatus {
  const OrderDeadlineStatus({
    required this.label,
    required this.overdue,
    required this.within24Hours,
  });

  final String label;
  final bool overdue;
  final bool within24Hours;
}

