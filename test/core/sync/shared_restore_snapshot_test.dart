import 'package:flutter_app/core/sync/workspace_restore_transaction.dart';
import 'package:flutter_app/features/focus/state/focus_store.dart';
import 'package:flutter_app/features/orders/data/node_presets.dart';
import 'package:flutter_app/features/orders/state/order_store.dart';
import 'package:flutter_app/features/products/state/product_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('rollback restores data, assets and copied settings in the native order', () async {
    final orders = OrderStore();
    final products = ProductStore();
    final presets = NodePresetStore();
    final focus = FocusStore();
    addTearDown(() {
      orders.dispose();
      products.dispose();
      presets.dispose();
      focus.dispose();
    });
    final session = focus.start();
    final settings = <String, dynamic>{'themeMode': 'dark'};
    final baseline = captureWorkspaceRestoreBaseline(
      orderStore: orders, productStore: products,
      nodePresetStore: presets, focusStore: focus, settings: settings,
    );
    settings['themeMode'] = 'light';
    focus.replaceAll([]);
    final events = <String>[];
    await applyWorkspaceRestoreSnapshot(
      snapshot: baseline,
      orderStore: orders, productStore: products,
      nodePresetStore: presets, focusStore: focus,
      beforeSettings: () async {
        expect(focus.activeSession?.id, session.id);
        events.add('assets');
      },
      applySettings: (restored) async {
        expect(restored['themeMode'], 'dark');
        events.add('settings');
      },
    );
    expect(events, ['assets', 'settings']);
  });
}
