import 'package:flutter/material.dart';
import 'package:flutter_app/features/orders/domain/queue_order.dart';
import 'package:flutter_app/features/orders/state/order_store.dart';
import 'package:flutter_app/features/products/domain/finished_product.dart';
import 'package:flutter_app/features/products/state/product_store.dart';
import 'package:flutter_app/features/statistics/presentation/statistics_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('statistics keeps both income sections when there is no income',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final orders = OrderStore();
    final products = ProductStore();
    addTearDown(orders.dispose);
    addTearDown(products.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatisticsPage(store: orders, productStore: products),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('收入分类'), findsOneWidget);
    expect(find.text('收入分布'), findsOneWidget);
    expect(find.text('本月暂无收入分类'), findsOneWidget);
    expect(find.text('暂无收入'), findsOneWidget);

    products.addProduct(FinishedProduct(
      id: 'sold-product',
      title: '测试成品',
      platform: CommissionPlatform.huajia,
      saleType: ProductSaleType.single,
      price: 100,
      soldCount: 1,
      saleRecords: [DateTime.now()],
    ));
    await tester.pumpAndSettle();
    expect(find.text('收入分类'), findsOneWidget);
    expect(find.text('收入分布'), findsOneWidget);
    expect(find.text('画加'), findsOneWidget);
    expect(find.text('画加 100.0%'), findsOneWidget);
    expect(find.text('暂无收入'), findsNothing);

    products.replaceAll([]);
    await tester.pumpAndSettle();
    expect(find.text('收入分类'), findsOneWidget);
    expect(find.text('收入分布'), findsOneWidget);
    expect(find.text('暂无收入'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
