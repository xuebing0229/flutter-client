import 'package:flutter/material.dart';
import 'package:flutter_app/core/account/account_store.dart';
import 'package:flutter_app/core/features/app_feature_store.dart';
import 'package:flutter_app/core/sync/sync_coordinator.dart';
import 'package:flutter_app/core/cloud_sync/native_sync_coordinator_view_adapter.dart';
import 'package:flutter_app/features/orders/data/node_presets.dart';
import 'package:flutter_app/features/orders/domain/queue_order.dart';
import 'package:flutter_app/features/orders/presentation/order_dashboard_page.dart';
import 'package:flutter_app/features/orders/presentation/order_queue_page.dart';
import 'package:flutter_app/features/orders/state/order_store.dart';
import 'package:flutter_app/features/products/state/product_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final mode in ['list', 'card', 'overview']) {
    testWidgets('$mode: header and cards share a vertical scroll view',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final account = AccountStore();
      final orders = OrderStore();
      final products = ProductStore();
      final presets = NodePresetStore();
      final features = AppFeatureStore();
      final coordinator = SyncCoordinator(
        accountId: 'test-account',
        deviceId: 'test-device',
        deviceName: 'test',
        accountStore: account,
        orderStore: orders,
        productStore: products,
        nodePresetStore: presets,
        captureSettings: () => <String, dynamic>{},
        applySettings: (_) async {},
      );
      addTearDown(account.dispose);
      addTearDown(orders.dispose);
      addTearDown(products.dispose);
      addTearDown(presets.dispose);
      addTearDown(features.dispose);
      addTearDown(coordinator.dispose);

      for (var i = 0; i < 36; i++) {
        orders.addOrder(QueueOrder(
          id: 'order-$i',
          platform: CommissionPlatform.mihuashi,
          title: '测试排单 $i',
          clientName: '单主',
          tags: i == 35 ? ['OC'] : i == 34 ? ['oc'] : ['稿件'],
          deadline: i < 5
              ? DateTime.now().add(Duration(hours: i + 2))
              : null,
          nodePresetId: defaultNodePreset.id,
          nodePresetSnapshot: defaultNodePreset,
          currentNodeId: defaultNodePreset.nodes.first.id,
        ));
      }

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: OrderQueuePage(
            accountId: 'test-account',
            store: orders,
            nodePresetStore: presets,
            featureStore: features,
            syncCoordinator: NativeSyncCoordinatorViewAdapter(coordinator),
            cardView: mode == 'card',
            overviewView: mode == 'overview',
            onCardViewChanged: (_) {},
            sortModeName: 'defaultOrder',
            onSortModeChanged: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final scroll = find.byType(CustomScrollView);
      expect(scroll, findsOneWidget);
      final panel = find.byType(OrderDashboardPanel);
      final controller = tester.widget<CustomScrollView>(scroll).controller!;
      final before = tester.getTopLeft(panel).dy;
      expect(panel.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.timedDrag(
        find.text('近期截稿'),
        const Offset(0, -350),
        const Duration(milliseconds: 500),
      );
      await tester.pumpAndSettle();
      expect(controller.offset, greaterThan(100));
      // A fully scrolled-out sliver can be absent from the active widget tree.
      expect(panel.hitTestable(), findsNothing);
      expect(tester.takeException(), isNull);

      controller.jumpTo(0);
      await tester.pumpAndSettle();
      expect(panel.hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(panel).dy, closeTo(before, 1));
      expect(tester.takeException(), isNull);
      // The tag picker folds case, so filtering must keep both spellings.
      await tester.tap(find.widgetWithText(FilterChip, 'OC'));
      await tester.pumpAndSettle();
      expect(find.text('测试排单 35'), findsOneWidget);
      expect(find.text('测试排单 34'), findsOneWidget);
      expect(find.text('测试排单 33'), findsNothing);
      orders.deleteOrders(['order-35', 'order-34']);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, '全部')).selected, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
