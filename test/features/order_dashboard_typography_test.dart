import 'package:flutter/material.dart';
import 'package:flutter_app/features/orders/presentation/order_dashboard_page.dart';
import 'package:flutter_app/features/orders/state/order_store.dart';
import 'package:flutter_app/features/orders/domain/queue_order.dart';
import 'package:flutter_app/features/orders/data/node_presets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets('dashboard typography follows $platform layout', (tester) async {
      final desktop = platform == TargetPlatform.windows;
      await tester.binding.setSurfaceSize(Size(desktop ? 1200 : 390, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = OrderStore();
      addTearDown(store.dispose);
      for (var i = 0; i < 3; i++) {
        store.addOrder(QueueOrder(
          id: 'type-$i',
          platform: CommissionPlatform.mihuashi,
          title: '稿件 $i',
          clientName: '单主',
          deadline: DateTime.now().add(Duration(hours: i + 2)),
          nodePresetId: defaultNodePreset.id,
          nodePresetSnapshot: defaultNodePreset,
          currentNodeId: defaultNodePreset.nodes.first.id,
        ));
      }
      final theme = ThemeData(platform: platform);
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: OrderDashboardPanel(
              store: store,
              rangeHours: 24,
              onOrderTap: (_) {},
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final labels = Theme.of(
        tester.element(find.byType(OrderDashboardPanel)),
      ).textTheme;
      expect(labels.labelSmall?.fontSize, isNotNull);
      expect(labels.labelLarge?.fontSize, isNotNull);
      Text text(String value) => tester.widget<Text>(find.text(value));
      expect(text('总订单').style?.fontSize,
          (desktop ? labels.labelLarge : labels.labelSmall)?.fontSize);
      expect(tester.widget<Text>(find.text('3').first).style?.fontSize,
          (desktop ? labels.titleLarge : labels.titleMedium)?.fontSize);
      expect(text('近期截稿').style?.fontSize,
          (desktop ? labels.titleSmall : labels.labelMedium)?.fontSize);
      expect(text('稿件 0').style?.fontSize,
          (desktop ? labels.bodyMedium : labels.bodySmall)?.fontSize);
      expect(tester.getSize(find.byType(PageView)).height, desktop ? 68 : 56);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
