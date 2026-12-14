import 'package:flutter/material.dart';
import '../../shared/presentation/money.dart';

import '../../shared/presentation/layout_spacing.dart';
import '../../shared/presentation/calendar_month_grid.dart';

import '../../../core/features/app_feature_store.dart';
import '../../orders/data/node_presets.dart';
import '../../orders/domain/queue_order.dart';
import '../../orders/presentation/order_detail_page.dart';
import '../../orders/presentation/order_summary_card.dart';
import '../../orders/state/order_store.dart';
import '../../products/domain/finished_product.dart';
import '../../products/presentation/product_detail_page.dart';
import '../../products/presentation/product_summary_card.dart';
import '../../products/state/product_store.dart';

class SchedulePage extends StatefulWidget {
  const SchedulePage({
    required this.accountId,
    required this.store,
    required this.productStore,
    required this.nodePresetStore,
    required this.featureStore,
    super.key,
  });

  final String accountId;
  final OrderStore store;
  final ProductStore productStore;
  final NodePresetStore nodePresetStore;
  final AppFeatureStore featureStore;

  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage> {
  late DateTime _visibleMonth;
  late DateTime _selectedDate;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _visibleMonth = DateTime(now.year, now.month);
    _selectedDate = DateTime(now.year, now.month, now.day);
  }

  void _changeMonth(int delta) {
    setState(() {
      _visibleMonth = DateTime(_visibleMonth.year, _visibleMonth.month + delta);
      _selectedDate = DateTime(_visibleMonth.year, _visibleMonth.month, 1);
    });
  }

  void _selectDate(DateTime date) {
    setState(() => _selectedDate = date);
  }

  void _openOrder(QueueOrder order) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => OrderDetailPage(
          accountId: widget.accountId,
          store: widget.store,
          orderId: order.id,
          nodePresetStore: widget.nodePresetStore,
          featureStore: widget.featureStore,
        ),
      ),
    );
  }

  void _openProduct(FinishedProduct product) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProductDetailPage(
          accountId: widget.accountId,
          store: widget.productStore,
          productId: product.id,
          featureStore: widget.featureStore,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        widget.store,
        widget.productStore,
        widget.featureStore,
        widget.nodePresetStore,
      ]),
      builder: (context, _) {
        final days = <int, _ScheduleDay>{};
        _ScheduleDay day(DateTime date) =>
            days.putIfAbsent(date.day, _ScheduleDay.new);
        for (final order in widget.store.orders) {
          final deadline = order.deadline;
          if (!order.isArchived &&
              !order.isCompleted &&
              deadline != null &&
              DateUtils.isSameMonth(deadline, _visibleMonth)) {
            day(deadline).pending.add(order);
          }
          final completed = order.completedAt;
          if (completed != null &&
              order.archiveOutcome != OrderArchiveOutcome.terminated &&
              DateUtils.isSameMonth(completed, _visibleMonth)) {
            day(completed).completed.add(order);
          }
          final incomeAt = order.incomeDate;
          if (incomeAt != null &&
              DateUtils.isSameDay(incomeAt, _selectedDate)) {
            day(incomeAt).income += order.settlementIncome;
          }
        }
        if (widget.featureStore.products) {
          for (final product in widget.productStore.products) {
            for (final soldAt in product.saleRecords) {
              if (!DateUtils.isSameMonth(soldAt, _visibleMonth)) continue;
              day(soldAt).sales.add(
                _ProductSaleOccurrence(product: product, soldAt: soldAt),
              );
            }
          }
        }
        final selected = day(_selectedDate);
        final pendingSelected = selected.pending;
        final completedSelected = selected.completed;
        final productSalesSelected = selected.sales
          ..sort((a, b) => a.soldAt.compareTo(b.soldAt));
        final dailyIncome = productSalesSelected.fold<double>(
          selected.income,
          (sum, sale) => sum + sale.product.realIncome,
        );

        return ListView(
          padding: AppLayoutSpacing.tabScrollPadding(left: 0, top: 0, right: 0),
          children: [
            _MonthHeader(
              month: _visibleMonth,
              onPrevious: () => _changeMonth(-1),
              onNext: () => _changeMonth(1),
            ),
            const _WeekdayHeader(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: _MonthGrid(
                month: _visibleMonth,
                selectedDate: _selectedDate,
                days: days,
                onSelect: _selectDate,
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          _formatSelectedDate(_selectedDate),
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          '当日收入 ¥${formatMoney(dailyIncome)}',
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  _SectionTitle(
                    title: '待交稿',
                    count: pendingSelected.length,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(height: 8),
                  if (pendingSelected.isEmpty)
                    const _EmptySection(text: '这一天没有待交稿')
                  else
                    ..._cards(pendingSelected),
                  const SizedBox(height: 18),
                  _SectionTitle(
                    title: '已交稿',
                    count: completedSelected.length,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                  const SizedBox(height: 8),
                  if (completedSelected.isEmpty)
                    const _EmptySection(text: '这一天没有已交稿')
                  else
                    ..._cards(completedSelected),
                  if (widget.featureStore.products) ...[
                    const SizedBox(height: 18),
                    _SectionTitle(
                      title: '成品售出',
                      count: productSalesSelected.length,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 8),
                    if (productSalesSelected.isEmpty)
                      const _EmptySection(text: '这一天没有成品售出')
                    else
                      ..._productSaleCards(productSalesSelected),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _cards(List<QueueOrder> orders) {
    final widgets = <Widget>[];
    for (var index = 0; index < orders.length; index++) {
      final order = orders[index];
      widgets.add(
        OrderSummaryCard(
          order: order,
          onTap: () => _openOrder(order),
          showClient: widget.featureStore.clientInfo,
          showNodeProgress: widget.featureStore.nodeProgress,
        ),
      );
      if (index != orders.length - 1) {
        widgets.add(const SizedBox(height: 10));
      }
    }
    return widgets;
  }

  List<Widget> _productSaleCards(List<_ProductSaleOccurrence> sales) {
    final widgets = <Widget>[];

    for (var index = 0; index < sales.length; index++) {
      final sale = sales[index];
      widgets.add(
        ProductSummaryCard(
          product: sale.product,
          saleTime: sale.soldAt,
          onTap: () => _openProduct(sale.product),
        ),
      );
      if (index != sales.length - 1) {
        widgets.add(const SizedBox(height: 10));
      }
    }

    return widgets;
  }

  String _formatSelectedDate(DateTime value) {
    return '${value.year}年${value.month}月${value.day}日';
  }
}

class _MonthHeader extends StatelessWidget {
  const _MonthHeader({
    required this.month,
    required this.onPrevious,
    required this.onNext,
  });

  final DateTime month;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final desktop = MediaQuery.sizeOf(context).width >= 900;

    return Padding(
      padding: EdgeInsets.fromLTRB(12, desktop ? 6 : 10, 12, desktop ? 4 : 8),
      child: Row(
        children: [
          IconButton(
            tooltip: '上个月',
            onPressed: onPrevious,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Expanded(
            child: Text(
              '${month.year} 年 ${month.month} 月',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                fontSize: desktop ? 28 : null,
              ),
            ),
          ),
          IconButton(
            tooltip: '下个月',
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }
}

class _WeekdayHeader extends StatelessWidget {
  const _WeekdayHeader();

  static const _labels = ['日', '一', '二', '三', '四', '五', '六'];

  @override
  Widget build(BuildContext context) {
    final desktop = MediaQuery.sizeOf(context).width >= 900;
    final color = Theme.of(context).colorScheme.onSurfaceVariant;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: desktop ? 2 : 4),
      child: Row(
        children: [
          for (final label in _labels)
            Expanded(
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w600,
                    fontSize: desktop ? 16 : null,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ScheduleDay {
  final pending = <QueueOrder>[];
  final completed = <QueueOrder>[];
  final sales = <_ProductSaleOccurrence>[];
  double income = 0;
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.selectedDate,
    required this.days,
    required this.onSelect,
  });

  final DateTime month;
  final DateTime selectedDate;
  final Map<int, _ScheduleDay> days;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= 900;
        // Desktop cells have much more horizontal room than a phone. Keep the
        // month compact vertically and spend that room on readable labels.
        final hasThreeLabels = days.values.any(
          (day) =>
              day.pending.isNotEmpty &&
              day.completed.isNotEmpty &&
              day.sales.isNotEmpty,
        );
        final cellHeight = desktop
            ? (constraints.maxWidth / 7 * 0.45).clamp(64.0, 74.0).toDouble()
            : (constraints.maxWidth / 7 * 1.05)
                  .clamp(hasThreeLabels ? 76.0 : 64.0, 96.0)
                  .toDouble();

        final now = DateTime.now();
        return buildCalendarMonthGrid(
          month: month,
          cellHeight: cellHeight,
          dayBuilder: (date) {
            final day = days[date.day];
            final selected = DateUtils.isSameDay(date, selectedDate);
            final today = DateUtils.isSameDay(date, now);

            return _CalendarCell(
              date: date,
              pending: day?.pending.length ?? 0,
              completed: day?.completed.length ?? 0,
              sold: day?.sales.length ?? 0,
              selected: selected,
              today: today,
              desktop: desktop,
              onTap: () => onSelect(date),
            );
          },
        );
      },
    );
  }
}

class _CalendarCell extends StatelessWidget {
  const _CalendarCell({
    required this.date,
    required this.pending,
    required this.completed,
    required this.sold,
    required this.selected,
    required this.today,
    required this.desktop,
    required this.onTap,
  });

  final DateTime date;
  final int pending;
  final int completed;
  final int sold;
  final bool selected;
  final bool today;
  final bool desktop;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.all(desktop ? 1 : 2),
      child: InkWell(
        borderRadius: BorderRadius.circular(desktop ? 10 : 12),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: EdgeInsets.symmetric(
            vertical: desktop ? 3 : 5,
            horizontal: 3,
          ),
          decoration: BoxDecoration(
            color: selected
                ? colors.primary.withValues(alpha: 0.12)
                : Colors.transparent,
            border: Border.all(
              color: selected ? colors.primary : Colors.transparent,
              width: 1.5,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${date.day}',
                    style: TextStyle(
                      fontWeight: selected || today
                          ? FontWeight.w800
                          : FontWeight.w600,
                      fontSize: desktop ? 18 : 14,
                      decoration: today ? TextDecoration.underline : null,
                      decorationColor: colors.primary,
                      decorationThickness: 2.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              if (pending + completed + sold > 0)
                Flexible(
                  flex: desktop ? 1 : 2,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Flex(
                      direction: desktop ? Axis.horizontal : Axis.vertical,
                      mainAxisSize: MainAxisSize.min,
                      spacing: desktop ? 6 : 1,
                      children: [
                        for (final (label, count, color) in [
                          ('待', pending, colors.error),
                          ('已', completed, colors.onSurface),
                          ('售', sold, colors.primary),
                        ])
                          if (count > 0)
                            Text(
                              '$label $count',
                              style: TextStyle(
                                color: color,
                                height: 1.2,
                                fontSize: desktop ? 13 : 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProductSaleOccurrence {
  const _ProductSaleOccurrence({required this.product, required this.soldAt});

  final FinishedProduct product;
  final DateTime soldAt;
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({
    required this.title,
    required this.count,
    required this.color,
  });

  final String title;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Text(
          '$title $count',
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

class _EmptySection extends StatelessWidget {
  const _EmptySection({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        text,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
  }
}
