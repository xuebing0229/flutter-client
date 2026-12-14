import '../../orders/domain/queue_order.dart';
import '../../products/domain/finished_product.dart';

/// One snapshot for the totals, platform breakdown and rolling five months.
class IncomeSummary {
  IncomeSummary(
    DateTime month,
    Iterable<QueueOrder> orders,
    Iterable<FinishedProduct> products,
  ) {
    void record(DateTime date, CommissionPlatform platform, double amount) {
      if (date.year == month.year) yearTotal += amount;
      final offset = (month.year - date.year) * 12 + month.month - date.month;
      if (offset < 0 || offset >= trend.length) return;
      trend[trend.length - 1 - offset] += amount;
      if (offset != 0) return;
      incomeCount++;
      if (platform == CommissionPlatform.archivedOffline) {
        platform = CommissionPlatform.offline;
      }
      byPlatform[platform] = (byPlatform[platform] ?? 0) + amount;
    }

    for (final order in orders) {
      final date = order.incomeDate;
      if (date != null) {
        record(date, order.platform, order.settlementIncome);
      } else if (!order.isArchived &&
          !order.isCompleted &&
          order.deadline?.year == month.year &&
          order.deadline?.month == month.month) {
        pendingCount++;
        pendingTotal += order.realIncome;
      }
    }
    for (final product in products) {
      if (product.saleRecords.isEmpty) continue;
      final amount = product.realIncome;
      for (final date in product.saleRecords) {
        record(date, product.platform, amount);
      }
    }
  }

  final trend = List<double>.filled(5, 0);
  final byPlatform = <CommissionPlatform, double>{};
  double get total => trend.last;
  double yearTotal = 0;
  double pendingTotal = 0;
  int pendingCount = 0;
  int incomeCount = 0;
}
