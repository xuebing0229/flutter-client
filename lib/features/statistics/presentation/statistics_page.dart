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
        final platformColors = statisticsPlatformColors(Theme.of(context));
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
              colors: platformColors,
            ),
            ],
            if (positiveTotal > 0) ...[
            const SizedBox(height: 12),
            _DistributionCard(
              totals: platformTotals,
              total: positiveTotal,
              colors: platformColors,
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
    required this.colors,
  });

  final Map<CommissionPlatform, double> totals;
  final double total;
  final List<Color> colors;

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
                    color: colors[entry.key.index],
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
                  backgroundColor: statisticsTrackColor(Theme.of(context), color),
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
    required this.colors,
  });

  final Map<CommissionPlatform, double> totals;
  final double total;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    final active = <_DistributionItem>[];
    for (final entry in totals.entries) {
      if (entry.value > 0) {
        active.add(
          _DistributionItem(
            platform: entry.key,
            amount: entry.value,
            color: colors[entry.key.index],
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
    final barColors = statisticsTrendColors(Theme.of(context));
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
                      color: values[i] < 0 ? barColors.negative : barColors.positive,
                    ) : _MonthBar(
                      month: months[i],
                      value: values[i],
                      maxValue: maxValue,
                      color: barColors.positive,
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
    required this.color,
  });

  final DateTime month;
  final double value;
  final double maxValue;
  final Color color;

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
            color: color,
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
    required this.color,
  });

  final DateTime month;
  final double value;
  final double zero;
  final double scale;
  final Color color;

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
                      color: color,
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

// Statistics alone need quantitative color separation. Other UI continues
// to use the unmodified theme tokens.
const _minimumChartGap = 0.11;
const _minimumChartContrast = 2.0;

bool _isImageTheme(ThemeData theme) =>
    theme.extension<GuildStyleTheme>()?.background.a == 0;

// A user image has no single background color. Use the same nominal
// light/dark base for glass and cover so the legend colors remain stable.
Color statisticsChartSurface(ThemeData theme) {
  final base = theme.brightness == Brightness.dark ? Colors.black : Colors.white;
  if (_isImageTheme(theme)) return base;
  final style = theme.extension<GuildStyleTheme>();
  final surface = style == null || style.isClassic
      ? theme.colorScheme.surface
      : style.surface;
  return Color.alphaBlend(surface, base);
}

double _chartContrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

double _chartGap(Color a, Color b) => math.max(
      (a.r - b.r).abs(),
      math.max((a.g - b.g).abs(), (a.b - b.b).abs()),
    );

bool _chartPaletteReadable(List<Color> colors, Color surface) {
  for (var i = 0; i < colors.length; i++) {
    if (_chartContrast(colors[i], surface) < _minimumChartContrast) return false;
    for (var j = 0; j < i; j++) {
      if (_chartGap(colors[i], colors[j]) < _minimumChartGap) return false;
    }
  }
  return true;
}

/// Keep the theme-derived palette when it works; otherwise spread tones
/// within the original hue family, including entirely monochrome themes.
List<Color> statisticsPlatformColors(ThemeData theme) {
  final scheme = theme.colorScheme;
  final imageTheme = _isImageTheme(theme);
  final surface = statisticsChartSurface(theme);
  if (!imageTheme) {
    final colors = <Color>[
      scheme.primary,
      scheme.secondary,
      scheme.tertiary,
      Color.lerp(scheme.primary, scheme.secondary, 0.5)!,
      Color.lerp(scheme.secondary, scheme.tertiary, 0.5)!,
      Color.lerp(scheme.tertiary, scheme.primary, 0.5)!,
    ].map((color) => color.withValues(alpha: 1)).toList();
    if (_chartPaletteReadable(colors, surface)) return colors;
  }

  final seed = HSLColor.fromColor(imageTheme ? scheme.onSurface : scheme.primary)
      .withAlpha(1);
  // A tiny nonzero saturation loses its hue when converted to an 8-bit
  // color near black or white. Keep neutral seeds neutral and give tinted
  // seeds just enough chroma to preserve their hue.
  final hueSeed = seed.withSaturation(
    seed.saturation == 0 ? 0.0 : seed.saturation.clamp(0.04, 0.80).toDouble(),
  );
  bool inHueFamily(Color color) {
    if (seed.saturation == 0) return true;
    final actual = HSLColor.fromColor(color);
    if (actual.saturation == 0) return false;
    final delta = (actual.hue - seed.hue).abs();
    return math.min(delta, 360 - delta) <= 27;
  }
  final dark = theme.brightness == Brightness.dark;
  const hueOffsets = <double>[0, 12, -16, 20, -24, 5];
  const imageTones = <double>[0.24, 0.64, 0.40, 0.76, 0.32, 0.52];
  const colorTones = <double>[0.18, 0.54, 0.42, 0.78, 0.30, 0.66];
  final tones = imageTheme ? imageTones : colorTones;
  final original = [
    for (var i = 0; i < tones.length; i++)
      hueSeed
          .withHue((seed.hue + hueOffsets[i] + 360) % 360)
          .withLightness(dark ? 1 - tones[i] : tones[i])
          .toColor(),
  ];
  if (original.every(inHueFamily) && _chartPaletteReadable(original, surface)) {
    return original;
  }

  // Find the widest evenly separated set of visible tones. A tone ramp
  // also handles equal primary/secondary colors without inventing a hue.
  const order = <int>[0, 3, 2, 5, 1, 4];
  final candidates = [
    for (var i = 1; i < 100; i++)
      hueSeed.withLightness((dark ? 100 - i : i) / 100).toColor(),
  ].where(inHueFamily).toList();
  List<Color>? separated(double contrast, double minimumGap) {
    final visible = candidates
        .where((color) => _chartContrast(color, surface) >= contrast)
        .toList();
    for (var step = 20; step >= (minimumGap * 100).round(); step--) {
      final selected = <Color>[];
      for (final color in visible) {
        if (selected.every((other) => _chartGap(other, color) >= step / 100)) {
          selected.add(color);
          if (selected.length == tones.length) break;
        }
      }
      if (selected.length == tones.length) {
        return [for (final index in order) selected[index]];
      }
    }
    return null;
  }

  for (final contrast in [3.0, 2.5, _minimumChartContrast]) {
    final colors = separated(contrast, _minimumChartGap);
    if (colors != null) return colors;
  }
  // Mid-tone custom backgrounds can leave too little room for six widely
  // spaced shades. Keep every mark visible and use the widest remaining gap.
  return separated(_minimumChartContrast, 0.01)!;
}

Color statisticsPlatformColor(ThemeData theme, CommissionPlatform platform) =>
    statisticsPlatformColors(theme)[platform.index];

/// Use the existing track if it remains distinguishable from this fill.
Color statisticsTrackColor(ThemeData theme, Color fill) {
  final surface = statisticsChartSurface(theme);
  final track = theme.colorScheme.surfaceContainerHighest;
  if (_chartContrast(fill, Color.alphaBlend(track, surface)) >=
      _minimumChartContrast) {
    return track;
  }
  final tinted = Color.lerp(surface, fill, 0.10)!;
  return _chartContrast(fill, tinted) >= _minimumChartContrast
      ? tinted
      : surface;
}

Color _readableTrendColor(Color preferred, Color surface, {Color? distinctFrom}) {
  final original = preferred.withValues(alpha: 1);
  bool readable(Color color) =>
      _chartContrast(color, surface) >= _minimumChartContrast &&
      (distinctFrom == null || _chartGap(color, distinctFrom) >= _minimumChartGap);
  if (readable(original)) return original;

  final seed = HSLColor.fromColor(original);
  Color? best;
  var closest = double.infinity;
  for (var i = 0; i <= 100; i++) {
    final tone = i / 100;
    final color = seed.withLightness(tone).toColor();
    final distance = (tone - seed.lightness).abs();
    if (readable(color) && distance < closest) {
      closest = distance;
      best = color;
    }
  }
  return best ?? original;
}

/// All months share one positive color; only losses use the warning hue.
({Color positive, Color negative}) statisticsTrendColors(ThemeData theme) {
  final scheme = theme.colorScheme;
  final surface = statisticsChartSurface(theme);
  final positive = _readableTrendColor(scheme.primary, surface);
  final negative = _readableTrendColor(
    scheme.error, surface, distinctFrom: positive,
  );
  return (positive: positive, negative: negative);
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
