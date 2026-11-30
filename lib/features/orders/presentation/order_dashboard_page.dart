import 'dart:async';

import 'package:flutter/material.dart';

import '../../shared/presentation/layout_spacing.dart';
import '../../shared/presentation/workspace_stats_card.dart';
import '../domain/order_dashboard.dart';
import '../state/order_store.dart';
import 'order_summary_card.dart';

class OrderDashboardPage extends StatefulWidget {
  const OrderDashboardPage({
    required this.store,
    required this.showClient,
    required this.openOrder,
    super.key,
  });

  final OrderStore store;
  final bool showClient;
  final void Function(BuildContext, String) openOrder;

  @override
  State<OrderDashboardPage> createState() => _OrderDashboardPageState();
}

class _OrderDashboardPageState extends State<OrderDashboardPage> {
  Timer? _timer;
  bool _showAllDeadlines = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final data = OrderDashboard(widget.store.orders, DateTime.now());
        final colors = Theme.of(context).colorScheme;
        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 760;
            final columns = wide ? 5 : (constraints.maxWidth >= 420 ? 3 : 2);
            final width = (constraints.maxWidth - 28 - 10 * (columns - 1)) /
                columns;
            final metrics = <(String, int, Color)>[
              ('总订单', data.total, colors.onSurface),
              ('未开始', data.notStarted, colors.onSurfaceVariant),
              ('制作中', data.inProgress, colors.primary),
              ('已完成', data.completed, colors.tertiary),
              ('逾期', data.overdue, colors.error),
            ];
            final deadlines = _deadlines(context, data);
            final breakdown = _breakdown(context, data);
            final activity = _activity(context, data);
            return ListView(
              padding: AppLayoutSpacing.tabScrollPaddingWithFab(
                left: 14,
                top: 12,
                right: 14,
              ),
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final metric in metrics)
                      SizedBox(
                        width: width,
                        child: WorkspaceStatsCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(metric.$1,
                                  style: Theme.of(context).textTheme.labelLarge),
                              const SizedBox(height: 8),
                              Text(
                                metric.$2.toString(),
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall
                                    ?.copyWith(
                                      color: metric.$3,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: deadlines),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 2,
                        child: Column(
                          children: [
                            activity,
                            const SizedBox(height: 12),
                            breakdown,
                          ],
                        ),
                      ),
                    ],
                  )
                else ...[
                  deadlines,
                  const SizedBox(height: 12),
                  activity,
                  const SizedBox(height: 12),
                  breakdown,
                ],
              ],
            );
          },
        );
      },
    );
  }

  Widget _heading(BuildContext context, String title) => Text(
        title,
        style: Theme.of(context)
            .textTheme
            .titleMedium
            ?.copyWith(fontWeight: FontWeight.w700),
      );

  Widget _deadlines(BuildContext context, OrderDashboard data) {
    final orders = _showAllDeadlines ? data.upcoming : data.upcoming.take(5);
    return WorkspaceStatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(context, '最近要交的稿'),
          const SizedBox(height: 12),
          if (data.upcoming.isEmpty) const Text('暂无待交稿'),
          for (final order in orders)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => widget.openOrder(context, order.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            order.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (widget.showClient && order.clientName.isNotEmpty)
                          Text(order.clientName),
                        Text(formatOrderDateTime(order.deadline!)),
                        OrderDeadlineStatusBadge(order: order, compact: true),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (data.upcoming.length > 5)
            TextButton(
              onPressed: () =>
                  setState(() => _showAllDeadlines = !_showAllDeadlines),
              child: Text(_showAllDeadlines ? '收起' : '查看全部'),
            ),
        ],
      ),
    );
  }

  Widget _activity(BuildContext context, OrderDashboard data) {
    final colors = Theme.of(context).colorScheme;
    final max = data.dailyCompleted.fold<int>(
      1,
      (current, count) => count > current ? count : current,
    );
    return WorkspaceStatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(context, '最近7天完成'),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < data.days.length; i++)
                Expanded(
                  child: Column(
                    children: [
                      Text(data.dailyCompleted[i].toString()),
                      const SizedBox(height: 4),
                      SizedBox(
                        height: 60,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: FractionallySizedBox(
                            widthFactor: .52,
                            heightFactor: data.dailyCompleted[i] / max,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colors.primary,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        data.days[i].day.toString() + '日',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _breakdown(BuildContext context, OrderDashboard data) {
    final colors = Theme.of(context).colorScheme;
    final rows = <(String, int, Color)>[
      ('未开始', data.notStarted, colors.onSurfaceVariant),
      for (final node in data.nodes.entries)
        (node.key, node.value, colors.primary),
      ('已完成', data.completed, colors.tertiary),
      if (data.terminated > 0) ('中止合作', data.terminated, colors.error),
      if (data.otherArchived > 0)
        ('其他归档', data.otherArchived, colors.onSurfaceVariant),
    ];
    return WorkspaceStatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(context, '状态分布'),
          const SizedBox(height: 12),
          for (final row in rows) ...[
            Row(
              children: [
                Expanded(child: Text(row.$1)),
                Text(row.$2.toString() + ' 单'),
              ],
            ),
            const SizedBox(height: 5),
            LinearProgressIndicator(
              value: data.total == 0 ? 0 : row.$2 / data.total,
              color: row.$3,
              backgroundColor: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(5),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}
