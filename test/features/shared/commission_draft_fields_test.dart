import 'package:flutter/material.dart';
import 'package:flutter_app/features/orders/domain/queue_order.dart';
import 'package:flutter_app/features/products/domain/finished_product.dart';
import 'package:flutter_app/features/shared/presentation/detail_form_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _Form extends StatefulWidget {
  const _Form({super.key});
  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> with CommissionDraftFields<_Form> {
  final price = TextEditingController();
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SingleChildScrollView(
      child: buildCommissionFields(priceController: price, priceLabel: '原始稿价'),
    ),
  );
  @override
  void dispose() {
    price.dispose();
    super.dispose();
  }
}

void main() {
  testWidgets('commission conflict detection shares baseline/local/remote rules', (tester) async {
    final key = GlobalKey<_FormState>();
    await tester.pumpWidget(MaterialApp(home: _Form(key: key)));
    final state = key.currentState!;
    const baseline = FinishedProduct(id: 'product-1', title: 'A',
        platform: CommissionPlatform.mihuashi, saleType: ProductSaleType.single,
        feeEnabled: true);
    final remote = baseline.copyWith(platform: CommissionPlatform.huajia, feeEnabled: false);
    expect(state.hasConcurrentCommissionChange(baseline, remote), isFalse);
    state.setCommissionPlatform(CommissionPlatform.offline);
    await tester.pump();
    expect(state.hasConcurrentCommissionChange(baseline, remote), isTrue);
    state.setCommissionPlatform(CommissionPlatform.huajia);
    await tester.pump();
    expect(state.hasConcurrentCommissionChange(baseline, remote), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('shared commission fields preserve platform defaults and percentage rules', (tester) async {
    final key = GlobalKey<_FormState>();
    await tester.pumpWidget(MaterialApp(home: _Form(key: key)));
    final state = key.currentState!;
    expect(state.commissionPlatform, CommissionPlatform.mihuashi);
    expect(state.commissionFeeEnabled, isTrue);
    state.setCommissionPlatform(CommissionPlatform.archivedOffline);
    await tester.pump();
    state.setCommissionOnlinePercent(63.5);
    await tester.pump();
    expect(state.commissionOnlineController.text, '63.5');
    expect(state.commissionOfflineController.text, '36.5');
    state.setCommissionPlatform(CommissionPlatform.huajia);
    await tester.pump();
    expect(state.commissionOnlinePercent, 100);
    expect(state.commissionFeeEnabled, isFalse);
    expect(state.commissionLoveLevel, HuajiaLoveLevel.none);
    expect(state.commissionOfflineController.text, '0');
    expect(find.text('原始稿价'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
