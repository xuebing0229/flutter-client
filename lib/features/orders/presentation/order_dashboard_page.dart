import 'package:flutter/material.dart';

import '../../shared/presentation/summary_card_widgets.dart';
import '../domain/order_dashboard.dart';
import '../domain/order_deadline_status.dart';
import '../domain/queue_order.dart';
import '../state/order_store.dart';
import 'order_deadline_ticks.dart';

class OrderDashboardPanel extends StatefulWidget {
  const OrderDashboardPanel({
    required this.store,
    required this.rangeHours,
    required this.onOrderTap,
    this.onRangeChanged,
    super.key,
  });

  final OrderStore store;
  final int rangeHours;
  final ValueChanged<int>? onRangeChanged;
  final ValueChanged<QueueOrder> onOrderTap;

  @override
  State<OrderDashboardPanel> createState() => _OrderDashboardPanelState();
}

class _OrderDashboardPanelState extends State<OrderDashboardPanel> {
  int? _localHours;
  final _pages = PageController(keepPage: false);

  @override
  void didUpdateWidget(OrderDashboardPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rangeHours != widget.rangeHours ||
        oldWidget.store != widget.store) {
      _resetPages();
    }
  }

  void _resetPages() {
    if (_pages.hasClients) _pages.jumpToPage(0);
  }

  int get _hours => widget.onRangeChanged == null
      ? _localHours ?? widget.rangeHours
      : widget.rangeHours;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  String _rangeLabel(int hours) => hours == 24
      ? '24h'
      : hours % 24 == 0
      ? '${hours ~/ 24}d'
      : '${hours}h';

  Future<void> _setRange(int value) async {
    var next = value;
    if (value == -1) {
      var input = (_hours % 24 == 0 ? _hours ~/ 24 : _hours).toString();
      final initialInput = input;
      var days = _hours % 24 == 0;
      final result = await showDialog<int>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('自定义截稿范围'),
            content: Row(
              children: [
                Expanded(
                  child: TextFormField(
                    initialValue: initialInput,
                    keyboardType: TextInputType.number,
                    onChanged: (value) => setDialogState(() => input = value),
                  ),
                ),
                const SizedBox(width: 12),
                DropdownButton<bool>(
                  value: days,
                  items: const [
                    DropdownMenuItem(value: false, child: Text('小时')),
                    DropdownMenuItem(value: true, child: Text('天')),
                  ],
                  onChanged: (value) => setDialogState(() => days = value!),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: _validHours(input, days) == null
                    ? null
                    : () => Navigator.pop(
                        dialogContext,
                        _validHours(input, days),
                      ),
                child: const Text('确定'),
              ),
            ],
          ),
        ),
      );
      if (!mounted || result == null) return;
      next = result;
    }
    final callback = widget.onRangeChanged;
    if (callback != null) {
      callback(next);
    } else {
      _resetPages();
      setState(() => _localHours = next);
    }
  }

  int? _validHours(String raw, bool days) {
    final value = int.tryParse(raw.trim());
    if (value == null || value < 1 || value > (days ? 3650 : 87600)) {
      return null;
    }
    return days ? value * 24 : value;
  }

  Widget _deadlineRow(
    BuildContext context,
    QueueOrder order,
    DateTime now, {
    required TextStyle? titleStyle,
    required TextStyle? remainingStyle,
    required double rowHeight,
  }) {
    final status = orderDeadlineStatus(order, now);
    return SizedBox(
      height: rowHeight,
      child: InkWell(
        onTap: () => widget.onOrderTap(order),
        child: Row(
          children: [
            Expanded(
              child: Text(
                order.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: titleStyle,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FittedBox(
                alignment: Alignment.centerRight,
                fit: BoxFit.scaleDown,
                child: Text(
                  status.label,
                  style: remainingStyle?.copyWith(
                    fontWeight: status.within24Hours
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: widget.store.orders.isEmpty ? null : orderDeadlineTicks,
    builder: (context, _) => _buildPanel(context),
  );

  Widget _buildPanel(BuildContext context) {
    final now = DateTime.now();
    final data = OrderDashboard(widget.store.orders, now, rangeHours: _hours);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final typography = theme.textTheme;
    final desktop = switch (theme.platform) {
      TargetPlatform.windows ||
      TargetPlatform.macOS ||
      TargetPlatform.linux => true,
      _ => MediaQuery.sizeOf(context).width >= 900,
    };
    final metricLabelStyle = desktop
        ? typography.labelLarge
        : typography.labelSmall;
    final metricValueStyle = desktop
        ? typography.titleLarge
        : typography.titleMedium;
    final headingStyle = desktop
        ? typography.titleSmall
        : typography.labelMedium;
    final deadlineTitleStyle = desktop
        ? typography.bodyMedium
        : typography.bodySmall;
    final remainingStyle = desktop
        ? typography.labelLarge
        : typography.labelSmall;
    final controlStyle = desktop
        ? typography.labelMedium
        : typography.labelSmall;
    final rowHeight =
        (desktop ? 34.0 : 28.0) *
        (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
          1.0,
          double.infinity,
        );
    final deadlinePages = (data.upcoming.length + 1) ~/ 2;
    final metrics = <(String, int)>[
      ('总订单', data.total),
      ('未开始', data.notStarted),
      ('进行中', data.inProgress),
      ('逾期', data.overdue),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 4),
      child: SummaryCardSurface(
        compact: true,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                for (var i = 0; i < metrics.length; i++) ...[
                  if (i > 0)
                    Container(
                      width: 1,
                      height: 24,
                      color: colors.outlineVariant,
                    ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            metrics[i].$1,
                            maxLines: 1,
                            style: metricLabelStyle?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          metrics[i].$2.toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: metricValueStyle?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: i == 3 && data.overdue > 0
                                ? colors.error
                                : colors.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            const Divider(height: 16),
            Row(
              children: [
                Icon(
                  Icons.event_outlined,
                  size: 16,
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '近期截稿',
                    style: headingStyle?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                if (deadlinePages > 1)
                  ListenableBuilder(
                    listenable: _pages,
                    builder: (context, _) {
                      final index =
                          _pages.hasClients &&
                              _pages.position.hasContentDimensions
                          ? _pages.page!.round().clamp(0, deadlinePages - 1)
                          : 0;
                      Widget arrow(bool previous) => IconButton(
                        tooltip: previous ? '上一页' : '下一页',
                        iconSize: 18,
                        constraints: const BoxConstraints.tightFor(
                          width: 32,
                          height: 32,
                        ),
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          previous ? Icons.chevron_left : Icons.chevron_right,
                        ),
                        onPressed:
                            (previous ? index == 0 : index == deadlinePages - 1)
                            ? null
                            : () => _pages.animateToPage(
                                index + (previous ? -1 : 1),
                                duration: const Duration(milliseconds: 180),
                                curve: Curves.easeOut,
                              ),
                      );
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (desktop) arrow(true),
                          Text(
                            '${index + 1}/$deadlinePages',
                            style: controlStyle,
                          ),
                          if (desktop) arrow(false),
                        ],
                      );
                    },
                  ),
                PopupMenuButton<int>(
                  tooltip: '设置截稿统计范围',
                  padding: EdgeInsets.zero,
                  onSelected: _setRange,
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 24, child: Text('24小时内')),
                    PopupMenuItem(value: 168, child: Text('7天内')),
                    PopupMenuItem(value: 720, child: Text('30天内')),
                    PopupMenuItem(value: -1, child: Text('自定义')),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_rangeLabel(_hours), style: controlStyle),
                        const Icon(Icons.expand_more_rounded, size: 14),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (data.upcoming.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('范围内暂无待交稿', style: deadlineTitleStyle),
              )
            else if (deadlinePages == 1)
              Column(
                children: [
                  for (final order in data.upcoming)
                    _deadlineRow(
                      context,
                      order,
                      now,
                      titleStyle: deadlineTitleStyle,
                      remainingStyle: remainingStyle,
                      rowHeight: rowHeight,
                    ),
                ],
              )
            else
              SizedBox(
                height: rowHeight * 2,
                child: PageView.builder(
                  itemCount: deadlinePages,
                  controller: _pages,
                  itemBuilder: (context, page) => Column(
                    children: [
                      for (final order in data.upcoming.skip(page * 2).take(2))
                        _deadlineRow(
                          context,
                          order,
                          now,
                          titleStyle: deadlineTitleStyle,
                          remainingStyle: remainingStyle,
                          rowHeight: rowHeight,
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
