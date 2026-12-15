import 'package:flutter_app/features/focus/domain/focus_session.dart';
import 'package:flutter_app/features/focus/presentation/focus_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_app/core/desktop_pet/desktop_pet_service.dart';
import 'package:flutter_app/features/focus/state/focus_store.dart';
import 'package:flutter_app/features/home/presentation/desktop_pet_page.dart';
import 'package:flutter_app/features/orders/state/order_store.dart';
import 'package:flutter_app/features/products/domain/finished_product.dart';
import 'package:flutter_app/features/orders/domain/queue_order.dart';
import 'package:flutter_app/features/shared/presentation/adjustment_widgets.dart';
import 'package:flutter_app/features/shared/presentation/concurrent_edit_dialog.dart';
import 'package:flutter_test/flutter_test.dart';

class _Settings extends DesktopPetSettings {
  int reads = 0;
  final writes = <String>[];
  @override
  bool get loaded => true;
  @override
  Future<void> load() async {
    reads++;
  }

  @override
  DesktopPetTextMode get textMode => DesktopPetTextMode.custom;
  @override
  Future<void> setCustomText(String value) async {
    writes.add(value);
  }
}

void main() {
  testWidgets('a newer conflict requires a new local overwrite choice', (tester) async {
    var latest = 1;
    int? saved;
    Set<String>? remote;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () => saveAfterConflictReview<int>(
          context: context,
          subject: '排单',
          readCurrent: () => latest,
          concurrentFields: (_) => ['稿费'],
          save: (value, fields) { saved = value; remote = fields; },
        ),
        child: const Text('保存'),
      ),
    ))));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    latest = 2;
    await tester.tap(find.text('保留本机修改'));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    expect(find.text('保留本机修改'), findsOneWidget);
    await tester.tap(find.text('使用同步版本'));
    await tester.pumpAndSettle();
    expect(saved, 2);
    expect(remote, {'稿费'});
  });

  testWidgets('a concurrent archive change blocks saving the draft', (tester) async {
    var saved = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () => saveAfterConflictReview<int>(
          context: context,
          subject: '排单',
          readCurrent: () => 1,
          concurrentFields: (_) => ['归档状态'],
          save: (_, _) => saved = true,
        ),
        child: const Text('保存'),
      ),
    ))));
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(saved, isFalse);
    expect(find.text('归档状态已同步变更，请取消本次编辑后重新编辑。'), findsOneWidget);
    expect(find.text('保留本机修改'), findsNothing);
  });

  testWidgets(
    'merged history uses the latest title and keeps free focus separate',
    (tester) async {
      final orders = OrderStore();
      final focus = FocusStore();
      addTearDown(orders.dispose);
      addTearDown(focus.dispose);
      focus.replaceAll([
        for (final i in [2, 1, 3])
          FocusSession(
            id: 'session-$i',
            startedAt: DateTime(2026, 1, i, 10),
            endedAt: DateTime(2026, 1, i, 11),
            orderId: i == 3 ? null : '__free__',
            orderTitleSnapshot: '稿件$i',
          ),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: FocusPanel(
                focusStore: focus,
                orderStore: orders,
                onOpenOrder: (_) async {},
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('按订单合并'));
      await tester.pumpAndSettle();
      expect(find.text('稿件2'), findsOneWidget);
      expect(find.textContaining('2 次专注'), findsOneWidget);
      expect(find.textContaining('1 次专注'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final showPet in [false, true]) {
    testWidgets(
      'focus without pet storage or pending pet edits on exit: $showPet',
      (tester) async {
        final orders = OrderStore();
        final focus = FocusStore();
        final settings = _Settings();
        addTearDown(orders.dispose);
        addTearDown(focus.dispose);
        addTearDown(settings.dispose);
        await tester.binding.setSurfaceSize(const Size(1100, 4200));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: DesktopPetPage(
              orderStore: orders,
              focusStore: focus,
              settings: settings,
              showDesktopPet: showPet,
              showFocus: true,
              onOpenOrder: (_) async {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(settings.reads, showPet ? 1 : 0);
        expect(find.text('专注计时'), findsOneWidget);
        if (showPet) {
          final field = find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.labelText == '自定义文字内容',
          );
          await tester.enterText(field, '初稿');
          await tester.enterText(field, '刚刚修改完');
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 400));
        expect(settings.writes, showPet ? ['刚刚修改完'] : isEmpty);
      },
    );
  }
  testWidgets(
    'dismissal after deletion ignores adjustment and keeps narrow dialog usable',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 460));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const product = FinishedProduct(
        id: 'sample',
        title: '样例',
        platform: CommissionPlatform.offline,
        saleType: ProductSaleType.single,
      );
      FinishedProduct? current = product;
      var saved = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => editCommissionAdjustment<FinishedProduct>(
                  context: context,
                  original: product,
                  supplement: true,
                  readCurrent: () => current,
                  save: (_, _) => saved = true,
                ),
                child: const Text('编辑'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '230');
      current = null;
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(saved, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'review includes new conflicts arriving while a previous choice is open',
    (tester) async {
      var latest = 1;
      var saved = 0;
      Set<String>? remote;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => saveAfterConflictReview<int>(
                  context: context,
                  subject: '排单',
                  readCurrent: () => latest,
                  concurrentFields: (v) => ['图名', if (v > 1) '单主'],
                  save: (v, fields) {
                    saved = v;
                    remote = fields;
                  },
                ),
                child: const Text('保存'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      latest = 2;
      await tester.tap(find.text('使用同步版本'));
      await tester.pumpAndSettle();
      expect(find.textContaining('单主'), findsOneWidget);
      await tester.tap(find.text('保留本机修改'));
      await tester.pumpAndSettle();
      expect(saved, 2);
      expect(remote, {'图名'});
    },
  );
}
