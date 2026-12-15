import 'package:flutter/material.dart';
import 'package:flutter_app/core/account/account_store.dart';
import 'package:flutter_app/core/features/app_feature_store.dart';
import 'package:flutter_app/core/sync/sync_coordinator.dart';
import 'package:flutter_app/core/cloud_sync/native_sync_coordinator_view_adapter.dart';
import 'package:flutter_app/features/orders/data/node_presets.dart';
import 'package:flutter_app/features/orders/domain/queue_order.dart';
import 'package:flutter_app/features/orders/state/order_store.dart';
import 'package:flutter_app/features/products/domain/finished_product.dart';
import 'package:flutter_app/features/products/presentation/product_page.dart';
import 'package:flutter_app/features/products/state/product_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<ProductStore> showProducts(WidgetTester tester, String id) async {
    final accountStore = AccountStore();
    final orders = OrderStore();
    final products = ProductStore();
    final presets = NodePresetStore();
    final features = AppFeatureStore();
    final coordinator = SyncCoordinator(
      accountId: 'test-account',
      deviceId: 'test-device',
      deviceName: 'test',
      accountStore: accountStore,
      orderStore: orders,
      productStore: products,
      nodePresetStore: presets,
      captureSettings: () => <String, dynamic>{},
      applySettings: (_) async {},
    );
    addTearDown(accountStore.dispose);
    addTearDown(orders.dispose);
    addTearDown(products.dispose);
    addTearDown(presets.dispose);
    addTearDown(features.dispose);
    addTearDown(coordinator.dispose);

    products.addProduct(
      FinishedProduct(
        id: id,
        title: '重复售出测试',
        platform: CommissionPlatform.mihuashi,
        saleType: ProductSaleType.multiple,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProductPage(
            accountId: 'test-account',
            store: products,
            featureStore: features,
            syncCoordinator: NativeSyncCoordinatorViewAdapter(coordinator),
            cardView: false,
            onCardViewChanged: (_) {},
            sortModeName: 'defaultOrder',
            onSortModeChanged: (_) {},
          ),
        ),
      ),
    );

    return products;
  }

  testWidgets(
    'sale amount or count changing during confirmation requires review',
    (tester) async {
      const id = 'changed';
      final products = await showProducts(tester, id);
      for (final changePrice in [true, false]) {
        await tester.tap(find.text('售出'));
        await tester.pumpAndSettle();
        if (changePrice) {
          products.updateProduct(products.byId(id).copyWith(price: 100));
        } else {
          products.markSold(id, clientName: '另一端');
        }
        final before = products.byId(id);
        await tester.tap(find.widgetWithText(FilledButton, '确认售出'));
        await tester.pumpAndSettle();
        expect(products.byId(id), same(before));
      }
    },
  );

  testWidgets('product search clears both query and scope as in Beta 275', (
    tester,
  ) async {
    await showProducts(tester, 'search');
    await tester.tap(find.byTooltip('选择搜索范围'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('图名'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '米画师');
    await tester.pumpAndSettle();
    expect(find.text('没有找到匹配的成品'), findsOneWidget);
    await tester.tap(find.byTooltip('清空'));
    await tester.pumpAndSettle();
    expect(find.text('重复售出测试'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '米画师');
    await tester.pumpAndSettle();
    expect(find.text('重复售出测试'), findsOneWidget);
    expect(find.text('没有找到匹配的成品'), findsNothing);
  });

  testWidgets(
    'duplicate rapid taps keep only one sale confirmation dialog in flight',
    (tester) async {
      final products = await showProducts(tester, 'duplicate-sale-product');
      final button = find.text('售出');
      final point = tester.getCenter(button);
      await tester.tap(button);
      await tester.tapAt(point);
      await tester.pump();

      expect(find.byType(AlertDialog), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(products.byId('duplicate-sale-product').soldCount, 0);
      expect(products.byId('duplicate-sale-product').saleRecords, isEmpty);
    },
  );

  testWidgets(
    'sale confirmation opened before remote archive cannot mutate archive',
    (tester) async {
      final products = await showProducts(tester, 'stale-sale-product');
      await tester.tap(find.text('售出'));
      await tester.pump();

      products.setArchived('stale-sale-product', true);
      final archivedAt = products.byId('stale-sale-product').archivedAt;
      await tester.pump();

      await tester.tap(find.widgetWithText(FilledButton, '确认售出'));
      await tester.pump();

      final product = products.byId('stale-sale-product');
      expect(product.isArchived, isTrue);
      expect(product.archivedAt, archivedAt);
      expect(product.soldCount, 0);
      expect(product.saleRecords, isEmpty);
      expect(find.text('成品状态已在另一处更新，请按当前状态重新确认售出。'), findsOneWidget);
    },
  );
}
