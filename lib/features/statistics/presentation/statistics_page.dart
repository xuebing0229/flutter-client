import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../../core/theme/guild_layered_material.dart';
import '../../../core/theme/guild_visual_theme.dart';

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
        return GuildAlertDialog(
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
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                            ),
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
                    SizedBox(
                      width: 300,
                      child: GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: 12,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        childAspectRatio: 2.15,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                      ),
                      itemBuilder: (context, index) {
                        final value = index + 1;
                        return ChoiceChip(
                          label: Text('$value 月'),
                          selected: month == value,
                          onSelected: (_) {
                            setDialogState(() => month = value);
                          },
                        );
                      },
                    ),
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
      animation: Listenable.merge([
        widget.store,
        widget.productStore,
      ]),
      builder: (context, _) {
        final summary = IncomeSummary(
          _selectedMonth, widget.store.orders, widget.productStore.products,
        );
        final total = summary.total;
        final platformTotals = summary.byPlatform;
        final positiveTotal = platformTotals.values
            .where((amount) => amount > 0)
            .fold<double>(0, (sum, amount) => sum + amount);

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
            _PeriodOverviewCard(
              yearIncome: summary.yearTotal,
              year: _selectedMonth.year,
            ),
            const SizedBox(height: 12),
            _SummaryCard(
              incomeCount: summary.incomeCount,
              incomeTotal: total,
              pendingCount: summary.pendingCount,
              pendingTotal: summary.pendingTotal,
            ),
            if (platformTotals.isNotEmpty) ...[
            const SizedBox(height: 12),
            _PlatformCategoryCard(
              totals: platformTotals,
              total: positiveTotal,
            ),
            ],
            if (positiveTotal > 0) ...[
            const SizedBox(height: 12),
            _DistributionCard(
              totals: platformTotals,
              total: positiveTotal,
            ),
            ],
            const SizedBox(height: 12),
            _MonthlyChangeCard(
              selectedMonth: _selectedMonth,
              values: summary.trend,
            ),
          ],
        );
      },
    );
  }
}

class _PeriodOverviewCard extends StatelessWidget {
  const _PeriodOverviewCard({
    required this.yearIncome,
    required this.year,
  });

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
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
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
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
          ),
        ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.incomeCount,
    required this.incomeTotal,
    required this.pendingCount,
    required this.pendingTotal,
  });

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
          Text(
            '¥ ${_money(amount)}',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w900,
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
            '月度收入',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 14),
          metricRow(
            label: '已收入',
            count: incomeCount,
            amount: incomeTotal,
          ),
          const SizedBox(height: 12),
          Divider(
            height: 1,
            color: theme.colorScheme.outlineVariant,
          ),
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
  const _PlatformCategoryCard({
    required this.totals,
    required this.total,
  });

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
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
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
                    color: statisticsPlatformColor(
                      Theme.of(context),
                      entry.key,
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
          child: Icon(
            Icons.sell_outlined,
            size: 18,
            color: color,
          ),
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
                  backgroundColor:
                      Theme.of(context).colorScheme.surfaceContainerHighest,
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
  const _DistributionCard({
    required this.totals,
    required this.total,
  });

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
            color: statisticsPlatformColor(
              Theme.of(context),
              entry.key,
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
            totals.values.any((value) => value < 0)
                ? '收入分布（仅正收入平台）' : '收入分布',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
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
                  emptyColor:
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                ),
                child: Center(
                  child: Text(
                    total <= 0 ? '暂无收入' : '¥${_money(total)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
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
              final percent =
                  total <= 0 ? 0.0 : item.amount / total * 100;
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
  const _MonthlyChangeCard({
    required this.selectedMonth,
    required this.values,
  });

  final DateTime selectedMonth;
  final List<double> values;

  @override
  Widget build(BuildContext context) {
    final months = List.generate(
      5,
      (index) => DateTime(
        selectedMonth.year,
        selectedMonth.month - 4 + index,
      ),
    );

    final maxValue = values.fold<double>(
      0,
      (max, value) => value > max ? value : max,
    );

    final hasLoss = values.any((value) => value < 0);
    final low = values.fold<double>(0, math.min);
    final scale = maxValue == low ? 0.0 : 136.0 / (maxValue - low);
    final zero = 24.0 + maxValue * scale;

    return WorkspaceStatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '收入月度变化',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            height: hasLoss ? 220 : 210,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < months.length; i++)
                  Expanded(
                    child: hasLoss ? _SignedMonthBar(
                      month: months[i], value: values[i], scale: scale, zero: zero,
                    ) : _MonthBar(
                      month: months[i],
                      value: values[i],
                      maxValue: maxValue,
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
    required this.maxValue,
  });

  final DateTime month;
  final double value;
  final double maxValue;

  @override
  Widget build(BuildContext context) {
    final ratio = maxValue <= 0 ? 0.0 : value / maxValue;
    final barHeight = 135.0 * ratio;

    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        SizedBox(
          height: 28,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value <= 0 ? '' : '¥${_compactMoney(value)}',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
        ),
        const SizedBox(height: 5),
        Container(
          width: 24,
          height: math.max(4, barHeight),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(6),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${month.year}.${month.month}',
          style: Theme.of(context).textTheme.labelSmall,
        ),
      ],
    );
  }
}

class _SignedMonthBar extends StatelessWidget {
  const _SignedMonthBar({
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
      canvas.drawArc(
        arcRect,
        -math.pi / 2,
        math.pi * 2,
        false,
        basePaint,
      );
      return;
    }

    var start = -math.pi / 2;
    for (final item in items) {
      final sweep = item.amount / total * math.pi * 2;
      basePaint.color = item.color;
      canvas.drawArc(
        arcRect,
        start,
        sweep,
        false,
        basePaint,
      );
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

/// Keep the theme's original chart palette when its six categories are
/// distinguishable. Similar accents instead share a hue family with separated
/// tones. Image themes retain their existing font-derived palette.
Color statisticsPlatformColor(ThemeData theme, CommissionPlatform platform) {
  final scheme = theme.colorScheme;
  final imageTheme = theme.extension<GuildStyleTheme>()?.background.a == 0;
  final index = platform.index;
  if (!imageTheme) {
    final colors = <Color>[
      scheme.primary,
      scheme.secondary,
      scheme.tertiary,
      Color.lerp(scheme.primary, scheme.secondary, 0.5)!,
      Color.lerp(scheme.secondary, scheme.tertiary, 0.5)!,
      Color.lerp(scheme.tertiary, scheme.primary, 0.5)!,
    ].map((color) => color.withValues(alpha: 1)).toList();
    // Different ARGB values alone do not prevent visually identical wedges.
    // Require a noticeable separation in at least one RGB channel.
    const minimumChannelSeparation = 0.11;
    var distinct = true;
    for (var i = 0; i < colors.length && distinct; i++) {
      for (var j = i + 1; j < colors.length; j++) {
        final a = colors[i];
        final b = colors[j];
        final separation = math.max(
          (a.r - b.r).abs(),
          math.max((a.g - b.g).abs(), (a.b - b.b).abs()),
        );
        if (separation < minimumChannelSeparation) {
          distinct = false;
          break;
        }
      }
    }
    if (distinct) return colors[index];
  }

  final seed = HSLColor.fromColor(imageTheme ? scheme.onSurface : scheme.primary);
  const hueOffsets = <double>[0, 12, -16, 20, -24, 5];
  const imageTones = <double>[0.24, 0.64, 0.40, 0.76, 0.32, 0.52];
  // A minimum lightness gap of 0.12 also separates completely gray palettes,
  // without introducing unrelated colors into a custom theme.
  const colorTones = <double>[0.18, 0.54, 0.42, 0.78, 0.30, 0.66];
  final tone = (imageTheme ? imageTones : colorTones)[index];
  return seed
      .withAlpha(1)
      .withHue((seed.hue + hueOffsets[index] + 360) % 360)
      .withSaturation(seed.saturation.clamp(0.0, 0.80).toDouble())
      .withLightness(theme.brightness == Brightness.dark ? 1 - tone : tone)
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
