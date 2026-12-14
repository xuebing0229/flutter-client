import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../shared/presentation/workspace_stats_card.dart';

import '../../shared/presentation/help_tooltip.dart';
import '../../shared/presentation/layout_spacing.dart';

import '../../orders/domain/queue_order.dart';
import '../../orders/state/order_store.dart';
import '../domain/income_summary.dart';
import '../../products/state/product_store.dart';

class StatisticsPage extends StatefulWidget {
  const StatisticsPage({
    required this.store,
    required this.productStore,
    super.key,
  });

  final OrderStore store;
  final ProductStore productStore;

  @override
  State<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends State<StatisticsPage> {
  late DateTime _selectedMonth;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedMonth = DateTime(now.year, now.month);
  }

  Future<void> _pickMonth() async {
    var year = _selectedMonth.year;
    var month = _selectedMonth.month;

    final picked = await showDialog<DateTime>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('选择月份'),
          scrollable: true,
          content: StatefulBuilder(
            builder: (context, setDialogState) {
              return SizedBox(
                width: 300,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          onPressed: () {
                            setDialogState(() => year -= 1);
                          },
                          icon: const Icon(Icons.chevron_left_rounded),
                        ),
                        Expanded(
                          child: Text(
                            '$year 年',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          onPressed: () {
                            setDialogState(() => year += 1);
                          },
                          icon: const Icon(Icons.chevron_right_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (var row = 0; row < 4; row++)
                      Row(
                        children: [
                          for (
                            var value = row * 3 + 1;
                            value <= row * 3 + 3;
                            value++
                          )
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: ChoiceChip(
                                  showCheckmark: false,
                                  labelPadding: EdgeInsets.zero,
                                  label: Center(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text('$value 月'),
                                    ),
                                  ),
                                  selected: month == value,
                                  onSelected: (_) =>
                                      setDialogState(() => month = value),
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              );
            },
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(context).pop(DateTime(year, month));
              },
              child: const Text('确定'),
            ),
          ],
        );
      },
    );

    if (picked != null && mounted) {
      setState(() => _selectedMonth = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([widget.store, widget.productStore]),
      builder: (context, _) {
        final summary = IncomeSummary(
          _selectedMonth,
          widget.store.orders,
          widget.productStore.products,
        );
        final year = _PeriodOverviewCard(
          yearIncome: summary.yearTotal,
          year: _selectedMonth.year,
        );
        final month = _SummaryCard(
          month: _selectedMonth,
          incomeCount: summary.incomeCount,
          incomeTotal: summary.total,
          pendingCount: summary.pendingCount,
          pendingTotal: summary.pendingTotal,
        );
        // A refund can exceed the original payment. Negative balances still
        // affect net income, but cannot be slices of the positive balances.
        final positiveTotal = summary.byPlatform.values
            .where((value) => value > 0)
            .fold<double>(0, (sum, value) => sum + value);
        final platforms = _PlatformCategoryCard(
          totals: summary.byPlatform,
          total: positiveTotal,
        );
        final distribution = _DistributionCard(
          totals: summary.byPlatform,
          total: positiveTotal,
        );
        final trend = _MonthlyChangeCard(
          selectedMonth: _selectedMonth,
          values: summary.trend,
        );
        return LayoutBuilder(
          builder: (context, constraints) {
            final wide =
                constraints.maxWidth >= 840 &&
                MediaQuery.textScalerOf(context).scale(16) <= 20;
            return ListView(
              padding: AppLayoutSpacing.tabScrollPadding(
                left: 14,
                top: 12,
                right: 14,
              ),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _pickMonth,
                    icon: const Icon(Icons.calendar_month_outlined, size: 18),
                    label: Text(
                      '${_selectedMonth.year}年${_selectedMonth.month}月',
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 12,
                          children: [year, month, platforms],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 12,
                          children: [distribution, trend],
                        ),
                      ),
                    ],
                  )
                else ...[
                  year,
                  const SizedBox(height: 12),
                  month,
                  const SizedBox(height: 12),
                  platforms,
                  const SizedBox(height: 12),
                  distribution,
                  const SizedBox(height: 12),
                  trend,
                ],
              ],
            );
          },
        );
      },
    );
  }
}

class _PeriodOverviewCard extends StatelessWidget {
  const _PeriodOverviewCard({required this.yearIncome, required this.year});

  final double yearIncome;
  final int year;

  @override
  Widget build(BuildContext context) {
    return WorkspaceStatsCard(
      child: _PeriodMetric(
        label: '$year 年度收入',
        value: yearIncome,
        helpText: '已结算排单 + 成品售出',
      ),
    );
  }
}

class _PeriodMetric extends StatelessWidget {
  const _PeriodMetric({
    required this.label,
    required this.value,
    required this.helpText,
  });

  final String label;
  final double value;
  final String helpText;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                label,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(width: 4),
            InlineHelpTooltip(message: helpText),
          ],
        ),
        const SizedBox(height: 10),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            '¥ ${_money(value)}',
            style: Theme.of(
              context,
            ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w900),
          ),
        ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.month,
    required this.incomeCount,
    required this.incomeTotal,
    required this.pendingCount,
    required this.pendingTotal,
  });

  final DateTime month;
  final int incomeCount;
  final double incomeTotal;
  final int pendingCount;
  final double pendingTotal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    Widget metricRow({
      required String label,
      required int count,
      required double amount,
      String? helpText,
    }) {
      return Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    '$label $count 笔',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (helpText != null) ...[
                  const SizedBox(width: 6),
                  InlineHelpTooltip(message: helpText),
                ],
              ],
            ),
          ),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                '¥ ${_money(amount)}',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ],
      );
    }

    return WorkspaceStatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${month.year}年${month.month}月月度收入',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 14),
          metricRow(label: '已收入', count: incomeCount, amount: incomeTotal),
          const SizedBox(height: 12),
          Divider(height: 1, color: theme.colorScheme.outlineVariant),
          const SizedBox(height: 12),
          metricRow(
            label: '待收入',
            count: pendingCount,
            amount: pendingTotal,
            helpText: '统计本月截稿、尚未归档且未标记已交稿的排单预计收入。',
          ),
        ],
      ),
    );
  }
}

class _PlatformCategoryCard extends StatelessWidget {
  const _PlatformCategoryCard({required this.totals, required this.total});

  final Map<CommissionPlatform, double> totals;
  final double total;

  @override
  Widget build(BuildContext context) {
    return WorkspaceStatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '收入分类',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          if (totals.isEmpty)
            Text(
              '本月暂无收入分类',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            )
          else
            for (var index = 0; index < totals.entries.length; index++) ...[
              Builder(
                builder: (context) {
                  final entry = totals.entries.elementAt(index);
                  return _PlatformIncomeRow(
                    platform: entry.key,
                    amount: entry.value,
                    total: total,
                    color: _platformColor(
                      context,
                      CommissionPlatform.values.indexOf(entry.key),
                    ),
                  );
                },
              ),
              if (index != totals.entries.length - 1)
                const SizedBox(height: 17),
            ],
        ],
      ),
    );
  }
}

class _PlatformIncomeRow extends StatelessWidget {
  const _PlatformIncomeRow({
    required this.platform,
    required this.amount,
    required this.total,
    required this.color,
  });

  final CommissionPlatform platform;
  final double amount;
  final double total;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final ratio = total <= 0 ? 0.0 : (amount / total).clamp(0.0, 1.0);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: color.withValues(alpha: 0.12),
          child: Icon(Icons.sell_outlined, size: 18, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      platform.label,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    '¥${_money(amount)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 5,
                  color: color,
                  backgroundColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DistributionCard extends StatelessWidget {
  const _DistributionCard({required this.totals, required this.total});

  final Map<CommissionPlatform, double> totals;
  final double total;

  @override
  Widget build(BuildContext context) {
    final active = <_DistributionItem>[];
    for (final entry in totals.entries) {
      if (entry.value > 0) {
        active.add(
          _DistributionItem(
            platform: entry.key,
            amount: entry.value,
            color: _platformColor(
              context,
              CommissionPlatform.values.indexOf(entry.key),
            ),
          ),
        );
      }
    }

    return WorkspaceStatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            totals.values.any((value) => value < 0) ? '收入分布（仅正收入平台）' : '收入分布',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 18),
          Center(
            child: SizedBox(
              width: 190,
              height: 190,
              child: CustomPaint(
                painter: _DonutPainter(
                  items: active,
                  total: total,
                  emptyColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 36),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      total <= 0 ? '暂无收入' : '¥${_money(total)}',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          if (active.isEmpty)
            Text(
              '本月暂无收入分布',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            )
          else
            ...active.map((item) {
              final percent = total <= 0 ? 0.0 : item.amount / total * 100;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Container(
                      width: 11,
                      height: 11,
                      decoration: BoxDecoration(
                        color: item.color,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        '${item.platform.label} '
                        '${percent.toStringAsFixed(1)}%',
                      ),
                    ),
                    Text(
                      '¥${_money(item.amount)}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _MonthlyChangeCard extends StatelessWidget {
  const _MonthlyChangeCard({required this.selectedMonth, required this.values});
  final DateTime selectedMonth;
  final List<double> values;

  @override
  Widget build(BuildContext context) {
    final months = List.generate(
      values.length,
      (i) => DateTime(
        selectedMonth.year,
        selectedMonth.month - values.length + 1 + i,
      ),
    );
    final high = values.fold<double>(0, math.max);
    final low = values.fold<double>(0, math.min);
    final scale = high == low ? 0.0 : 136.0 / (high - low);
    final zero = 24.0 + high * scale;

    return WorkspaceStatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '收入月度变化',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: 220,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < months.length; i++)
                  Expanded(
                    child: _MonthBar(
                      month: months[i],
                      value: values[i],
                      zero: zero,
                      scale: scale,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthBar extends StatelessWidget {
  const _MonthBar({
    required this.month,
    required this.value,
    required this.zero,
    required this.scale,
  });

  final DateTime month;
  final double value;
  final double zero;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final negative = value < 0;
    final height = value.abs() * scale;
    final top = negative ? zero : zero - height;
    const radius = Radius.circular(6);
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        SizedBox(
          height: 184,
          child: Stack(
            alignment: Alignment.topCenter,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: zero,
                child: Divider(
                  height: 1,
                  color: theme.colorScheme.outlineVariant,
                ),
              ),
              if (value != 0) ...[
                Positioned(
                  top: top,
                  child: Container(
                    width: 24,
                    height: height,
                    decoration: BoxDecoration(
                      color: negative
                          ? theme.colorScheme.error
                          : theme.colorScheme.primary,
                      borderRadius: negative
                          ? const BorderRadius.vertical(bottom: radius)
                          : const BorderRadius.vertical(top: radius),
                    ),
                  ),
                ),
                Positioned(
                  top: negative ? top + height : top - 24,
                  left: 2,
                  right: 2,
                  height: 24,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '¥${_compactMoney(value)}',
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 28,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '${month.year}.${month.month}',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
        ),
      ],
    );
  }
}

class _DistributionItem {
  const _DistributionItem({
    required this.platform,
    required this.amount,
    required this.color,
  });

  final CommissionPlatform platform;
  final double amount;
  final Color color;
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({
    required this.items,
    required this.total,
    required this.emptyColor,
  });

  final List<_DistributionItem> items;
  final double total;
  final Color emptyColor;

  @override
  void paint(Canvas canvas, Size size) {
    final strokeWidth = 28.0;
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(strokeWidth / 2);
    final basePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    if (total <= 0 || items.isEmpty) {
      basePaint.color = emptyColor;
      canvas.drawArc(arcRect, -math.pi / 2, math.pi * 2, false, basePaint);
      return;
    }

    var start = -math.pi / 2;
    for (final item in items) {
      final sweep = item.amount / total * math.pi * 2;
      basePaint.color = item.color;
      final gap = items.length == 1 ? 0.0 : math.min(0.032, sweep * 0.15);
      canvas.drawArc(arcRect, start + gap / 2, sweep - gap, false, basePaint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) {
    return oldDelegate.items != items ||
        oldDelegate.total != total ||
        oldDelegate.emptyColor != emptyColor;
  }
}

Color _platformColor(BuildContext context, int index) {
  final scheme = Theme.of(context).colorScheme;
  if (index == 0) return scheme.primary;
  // Keep the palette anchored to the theme, even when all three accents match.
  final base = HSLColor.fromColor(scheme.primary);
  const shifts = [0, 64, 137, 204, 258, 314];
  return base
      .withHue((base.hue + shifts[index % shifts.length]) % 360)
      .withSaturation(base.saturation.clamp(0.32, 0.44))
      .withLightness(scheme.brightness == Brightness.dark ? 0.68 : 0.43)
      .toColor();
}

String _money(double value) {
  return value.toStringAsFixed(2);
}

String _compactMoney(double value) {
  if (value == value.roundToDouble()) {
    return value.toStringAsFixed(0);
  }
  return value.toStringAsFixed(1);
}
