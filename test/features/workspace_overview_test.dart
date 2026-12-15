import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_app/core/theme/guild_edition.dart';
import 'package:flutter_app/features/products/presentation/product_summary_card.dart';
import 'package:flutter_app/core/features/app_feature_store.dart';
import 'package:flutter_app/features/orders/data/node_presets.dart';
import 'package:flutter_app/features/orders/domain/queue_order.dart';
import 'package:flutter_app/features/orders/presentation/order_dashboard_page.dart';
import 'package:flutter_app/features/orders/presentation/order_summary_card.dart';
import 'package:flutter_app/features/orders/state/order_store.dart';
import 'package:flutter_app/features/products/domain/finished_product.dart';
import 'package:flutter_app/features/products/state/product_store.dart';
import 'package:flutter_app/features/schedule/presentation/schedule_page.dart';
import 'package:flutter_app/features/statistics/domain/income_summary.dart';
import 'package:flutter_app/features/statistics/presentation/statistics_page.dart';
import 'package:flutter_app/features/shared/presentation/collection_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

QueueOrder order(String id, DateTime date) => QueueOrder(
  id: id,
  title: id,
  clientName: '单主',
  platform: CommissionPlatform.offline,
  deadline: date,
  price: 120,
  nodePresetId: defaultNodePreset.id,
  nodePresetSnapshot: defaultNodePreset,
  currentNodeId: defaultNodePreset.nodes.first.id,
);

FinishedProduct product(List<DateTime> sales) => FinishedProduct(
  id: 'product',
  title: '多次售卖',
  platform: CommissionPlatform.archivedOffline,
  saleType: ProductSaleType.multiple,
  price: 25,
  saleRecords: sales,
  soldCount: sales.length,
);

void main() {
  test('pinned and regular ties keep their original order', () {
    final values = List.generate(120, (index) => index);
    final sorted = pinnedFirst<int>(
      values, isPinned: (i) => i.isEven, compare: (_, __) => 0,
    );
    expect(sorted, [
      ...values.where((i) => i.isEven),
      ...values.where((i) => i.isOdd),
    ]);
  });

  for (final edition in <GuildEdition?>[null, ...GuildEdition.values]) {
    testWidgets('overview fits long platform and sale labels in ${edition?.name}', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: edition?.theme(),
        home: GuildEditionScope(
          edition: edition,
          artwork: null,
          child: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: Scaffold(
              body: SizedBox(
                width: 132, height: 116,
                child: ProductOverviewSummaryCard(
                  product: const FinishedProduct(
                    id: 'preview',
                    title: '很长的成品名称需要在窄屏下保持可读',
                    platform: CommissionPlatform.archivedOffline,
                    saleType: ProductSaleType.multiple,
                    soldCount: 123,
                  ),
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      ));
      expect(find.text('留档线下'), findsOneWidget);
      expect(find.text('多次售卖'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'countdowns share a minute timer and stop with the last active badge',
    (tester) async {
      final now = DateTime.now();
      final draft = order('active', now.add(const Duration(hours: 2)));
      final timers = <Timer>[];
      Widget host(List<QueueOrder> orders) => MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              for (final o in orders) OrderDeadlineStatusBadge(order: o),
            ],
          ),
        ),
      );
      await runZoned(
        () async {
          await tester.pumpWidget(host([draft, order('second', now)]));
          expect(timers.where((timer) => timer.isActive), hasLength(1));
          await tester.pump(const Duration(minutes: 1));
          await tester.pumpWidget(
            host([
              draft.copyWith(completedAt: now),
              draft.copyWith(clearDeadline: true),
            ]),
          );
          expect(timers.where((timer) => timer.isActive), isEmpty);
          await tester.pumpWidget(host([draft]));
          expect(timers.where((timer) => timer.isActive), hasLength(1));
          await tester.pumpWidget(const SizedBox.shrink());
          expect(timers.where((timer) => timer.isActive), isEmpty);
        },
        zoneSpecification: ZoneSpecification(
          createPeriodicTimer: (self, parent, zone, period, callback) {
            final timer = parent.createPeriodicTimer(zone, period, callback);
            if (period == const Duration(minutes: 1)) timers.add(timer);
            return timer;
          },
        ),
      );
    },
  );

  testWidgets('refund losses stay in net income without inflating the donut', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1024, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.now();
    final orders = OrderStore()
      ..replaceAll([
        order('refund', now).copyWith(
          isArchived: true,
          settledAt: now,
          settledIncome: -180,
          archiveOutcome: OrderArchiveOutcome.terminated,
        ),
        order('paid', now).copyWith(
          isArchived: true,
          settledAt: now,
          settledIncome: 100,
          platform: CommissionPlatform.mihuashi,
        ),
      ]);
    final products = ProductStore();
    addTearDown(orders.dispose);
    addTearDown(products.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatisticsPage(store: orders, productStore: products),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('¥ -80.00'), findsNWidgets(2));
    expect(find.text('¥-80'), findsOneWidget);
    expect(find.textContaining('100.0%'), findsOneWidget);
    expect(find.text('收入分布（仅正收入平台）'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search scope remains visible after clearing the query', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    String scope = 'all';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => CollectionSearchField(
              controller: controller,
              query: controller.text,
              hintText: '搜索全部',
              filters: const [
                SearchFilterOption(id: 'all', label: '全部'),
                SearchFilterOption(id: 'title', label: '图名'),
              ],
              selectedFilter: scope,
              onFilterChanged: (next) => update(() => scope = next),
              onChanged: (_) => update(() {}),
              onClear: () => update(controller.clear),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('选择搜索范围'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('图名'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '稿件');
    await tester.pump();
    await tester.tap(find.byTooltip('清空'));
    await tester.pumpAndSettle();
    expect(controller.text, isEmpty);
    expect(find.text('搜索图名'), findsOneWidget);
    expect(find.byIcon(Icons.filter_alt_outlined), findsOneWidget);
  });

  test(
    'settlements, legacy delivery dates and repeat sales share a rolling window',
    () {
      final jan = DateTime(2026, 1, 2);
      final dec = DateTime(2025, 12, 31);
      final summary = IncomeSummary(
        jan,
        [
          order('pending', jan),
          order('delivered', jan).copyWith(completedAt: jan),
          order('partial', dec).copyWith(
            isArchived: true,
            completedAt: dec,
            settledAt: jan,
            settledIncome: 40,
            archiveOutcome: OrderArchiveOutcome.terminated,
          ),
          order('legacy', dec).copyWith(isArchived: true, completedAt: dec),
        ],
        [
          product([dec, jan, jan, DateTime(2026, 3)]),
        ],
      );
      expect(summary.yearTotal, 115);
      expect(summary.trend, [0, 0, 0, 145, 90]);
      expect(summary.total, 90);
      expect(summary.byPlatform, {CommissionPlatform.offline: 90});
      expect(summary.incomeCount, 3);
      expect(summary.pendingCount, 1);
      expect(summary.pendingTotal, 120);
    },
  );

  testWidgets(
    'desktop arrows and a range change keep the current page accurate',
    (tester) async {
      final store = OrderStore();
      addTearDown(store.dispose);
      final now = DateTime.now();
      store.replaceAll([
        for (var i = 1; i <= 5; i++) order('稿件$i', now.add(Duration(hours: i))),
      ]);
      Widget panel(int hours) => MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: Scaffold(
          body: OrderDashboardPanel(
            store: store,
            rangeHours: hours,
            onOrderTap: (_) {},
          ),
        ),
      );
      await tester.pumpWidget(panel(24));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('下一页'));
      await tester.pumpAndSettle();
      expect(find.text('2/3'), findsOneWidget);
      expect(find.text('稿件3'), findsOneWidget);
      await tester.pumpWidget(panel(168));
      await tester.pumpAndSettle();
      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('稿件1'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final width in [320.0, 1100.0]) {
    testWidgets(
      'calendar with all three labels and statistics at width $width',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final now = DateTime.now();
        final orders = OrderStore()
          ..replaceAll([
            order('pending', now),
            order('done', now).copyWith(isArchived: true, completedAt: now),
          ]);
        final products = ProductStore()
          ..replaceAll([
            product([now, now]),
          ]);
        final features = AppFeatureStore();
        final presets = NodePresetStore();
        for (final store in [orders, products, features, presets]) {
          addTearDown(store.dispose);
        }
        Widget host(Widget page) => MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, 1400),
              textScaler: TextScaler.linear(width < 400 ? 1.35 : 1),
            ),
            child: Scaffold(body: page),
          ),
        );
        await tester.pumpWidget(
          host(
            SchedulePage(
              accountId: 'test',
              store: orders,
              productStore: products,
              nodePresetStore: presets,
              featureStore: features,
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final label in ['待 1', '已 1', '售 2', '当日收入 ¥170']) {
          expect(find.text(label), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(
          host(StatisticsPage(store: orders, productStore: products)),
        );
        await tester.pumpAndSettle();
        expect(find.text('已收入 3 笔'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byIcon(Icons.calendar_month_outlined));
        await tester.pumpAndSettle();
        expect(find.text('12 月'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
