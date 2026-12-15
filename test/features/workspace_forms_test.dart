import 'package:flutter/material.dart';
import 'package:flutter_app/core/theme/guild_edition.dart';
import 'package:flutter_app/features/account/presentation/account_common_views.dart';
import 'package:flutter_app/features/orders/state/order_store.dart';
import 'package:flutter_app/features/products/domain/finished_product.dart';
import 'package:flutter_app/features/products/state/product_store.dart';
import 'package:flutter_app/features/orders/domain/queue_order.dart';
import 'package:flutter_app/features/shared/domain/receipt_style_store.dart';
import 'package:flutter_app/features/shared/presentation/receipt_center_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final edition in <GuildEdition?>[null, ...GuildEdition.values]) {
    testWidgets('account forms and receipts at phone width: ${edition?.name}', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Future<void> show(Widget page) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: edition?.theme(),
            home: GuildEditionScope(
              edition: edition,
              artwork: null,
              child: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 700),
                  textScaler: TextScaler.linear(1.25),
                ),
                child: page,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await show(
        AccountActivationView(
          onActivate:
              ({
                required activationCode,
                required accountName,
                required password,
              }) async {},
          onActivated: () {},
        ),
      );
      expect(find.byType(TextField), findsNWidgets(4));
      await show(
        AccountLoginView(
          initialAccountName: '测试账号',
          onLogin: ({required accountName, required password}) async => false,
          onChooseOther: () {},
          onRemove: () async {},
        ),
      );
      expect(find.text('测试账号'), findsOneWidget);
      await tester.ensureVisible(find.text('登录'));
      await tester.tap(find.text('登录'));
      await tester.pumpAndSettle();
      expect(find.text('账号名或密码不正确。'), findsOneWidget);
      await show(
        RevokedAccountView(
          onRejoin: () {},
          onChooseOther: () {},
          onRemove: () {},
        ),
      );
      expect(find.text('这台设备已解绑'), findsOneWidget);

      final orders = OrderStore();
      final products = ProductStore();
      final styles = ReceiptStyleStore();
      addTearDown(orders.dispose);
      addTearDown(products.dispose);
      addTearDown(styles.dispose);
      final date = DateTime(2026, 4, 4);
      products.addProduct(
        FinishedProduct(
          id: 'card',
          title: '成品测试',
          saleType: ProductSaleType.multiple,
          platform: CommissionPlatform.archivedOffline,
          isArchived: true,
          price: 100,
          saleRecords: [date],
          saleClientNames: {date.toUtc().toIso8601String(): 'Alice'},
        ),
      );
      await show(
        ReceiptCenterPage(
          orderStore: orders,
          productStore: products,
          receiptStyleStore: styles,
          accountName: '测试账号',
        ),
      );
      expect(find.text('成品测试'), findsOneWidget);
      await tester.tap(find.text('按单主生成'));
      await tester.pumpAndSettle();
      expect(find.text('Alice'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byType(TextField).last, '其他人');
      await tester.pumpAndSettle();
      expect(find.text('Alice'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
