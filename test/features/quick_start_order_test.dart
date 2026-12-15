import 'package:flutter/material.dart';
import 'package:flutter_app/core/features/app_feature_store.dart';
import 'package:flutter_app/core/finance/pricing_preset_store.dart';
import 'package:flutter_app/features/home/presentation/quick_start_guide_helpers.dart';
import 'package:flutter_app/features/orders/data/node_presets.dart';
import 'package:flutter_app/features/orders/domain/queue_order.dart';
import 'package:flutter_app/features/orders/presentation/add_order_page.dart';
import 'package:flutter_app/features/orders/state/order_store.dart';
import 'package:flutter_app/features/shared/presentation/spotlight_guide.dart';
import 'package:flutter_test/flutter_test.dart';

QueueOrder syncedOrder() => QueueOrder(
  id: 'elsewhere',
  title: '其他设备的排单',
  clientName: '单主',
  platform: CommissionPlatform.mihuashi,
  deadline: null,
  nodePresetId: defaultNodePreset.id,
  nodePresetSnapshot: defaultNodePreset,
  currentNodeId: defaultNodePreset.nodes.first.id,
);

void main() {
  for (final saved in [false, true]) {
    testWidgets('guide tracks only a locally saved order (saved: $saved)', (
      tester,
    ) async {
      final orders = OrderStore();
      final presets = NodePresetStore();
      final pricing = PricingPresetStore();
      final features = AppFeatureStore();
      for (final store in [orders, presets, pricing, features]) {
        addTearDown(store.dispose);
      }
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      final context = tester.element(find.byType(Scaffold));
      String? selected;
      final result = createFirstWorkspaceGuideOrder(
        context: context,
        accountId: 'test',
        orderStore: orders,
        nodePresetStore: presets,
        pricingPresetStore: pricing,
        featureStore: features,
        guideTargets: QuickStartGuideTargets(),
        openOrders: () async {},
        pushOrderEditor: (route) async {
          final editor =
              (route as MaterialPageRoute<void>).builder(context)
                  as AddOrderPage;
          if (saved) editor.onCreated!('local');
          orders.addOrder(syncedOrder());
        },
        onCreated: (id) => selected = id,
      );
      await tester.pump();
      await tester.pump();
      expect(await result, saved ? 'local' : isNull);
      expect(selected, saved ? 'local' : isNull);
    });
  }

  testWidgets('dismissing the archive prompt releases the guide', (
    tester,
  ) async {
    final orders = OrderStore()..addOrder(syncedOrder());
    addTearDown(orders.dispose);
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final context = tester.element(find.byType(Scaffold));
    bool? archived;
    waitForGuideOrderArchive(
      context: context,
      orderStore: orders,
      orderId: 'elsewhere',
    ).then((value) => archived = value);
    await tester.pumpAndSettle();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    expect(archived, isFalse);
  });
}
