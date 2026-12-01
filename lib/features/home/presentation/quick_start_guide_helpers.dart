import 'dart:async';

import 'package:flutter/material.dart';

import 'first_run_guide.dart';

import '../../../core/features/app_feature_store.dart';
import '../../../core/finance/pricing_preset_store.dart';
import '../../imports/presentation/screenshot_import_page.dart';
import '../../orders/data/node_presets.dart';
import '../../orders/presentation/add_order_page.dart';
import '../../orders/state/order_store.dart';
import '../../products/state/product_store.dart';
import '../../shared/presentation/spotlight_guide.dart';

Widget buildQuickStartAddOrderPage({
  required String accountId,
  required OrderStore orderStore,
  required NodePresetStore nodePresetStore,
  required PricingPresetStore pricingPresetStore,
  required AppFeatureStore featureStore,
  required QuickStartGuideTargets guideTargets,
}) {
  return AddOrderPage(
    accountId: accountId,
    store: orderStore,
    nodePresetStore: nodePresetStore,
    pricingPresetStore: pricingPresetStore,
    featureStore: featureStore,
    guideTargets: guideTargets,
  );
}

Widget buildQuickStartScreenshotImportPage({
  required String accountId,
  required OrderStore orderStore,
  required ProductStore productStore,
  required NodePresetStore nodePresetStore,
  required QuickStartGuideTargets guideTargets,
}) {
  return ScreenshotImportPage(
    kind: ScreenshotImportKind.orders,
    accountId: accountId,
    orderStore: orderStore,
    productStore: productStore,
    presetStore: nodePresetStore,
    guideTargets: guideTargets,
    autoPick: false,
  );
}

String? findNewGuideOrderId(
  Iterable<String> beforeIds,
  OrderStore orderStore,
) {
  final existing = beforeIds.toSet();
  for (final order in orderStore.orders.reversed) {
    if (!existing.contains(order.id)) return order.id;
  }
  return null;
}

Future<bool> waitForGuideOrderArchive({
  required BuildContext context,
  required OrderStore orderStore,
  required String orderId,
}) async {
  if (!orderStore.contains(orderId)) return false;
  if (orderStore.byId(orderId).isArchived) return true;

  final completer = Completer<bool>();
  void checkArchive() {
    if (completer.isCompleted) return;
    if (!orderStore.contains(orderId)) {
      completer.complete(false);
    } else if (orderStore.byId(orderId).isArchived) {
      completer.complete(true);
    }
  }

  orderStore.addListener(checkArchive);
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  final controller = messenger.showSnackBar(
    SnackBar(
      duration: const Duration(minutes: 30),
      content: const Text('现在试着长按刚创建的排单 → 归档。完成归档后，新手引导会自动继续。'),
      action: SnackBarAction(
        label: '跳过练习',
        onPressed: () {
          if (!completer.isCompleted) completer.complete(false);
        },
      ),
    ),
  );
  try {
    final archived = await completer.future;
    controller.close();
    return archived;
  } finally {
    orderStore.removeListener(checkArchive);
  }
}

/// Native quick-start navigation sequence shared by both workspace hosts.
/// Hosts provide only their navigator and platform-specific preview actions.
Future<void> goToWorkspaceGuideDestination({
  required BuildContext context,
  required QuickStartGuideDestination destination,
  required bool Function(QuickStartGuideDestination) isAvailable,
  required Future<void> Function() closePreview,
  required int? Function(QuickStartGuideDestination) tabIndexFor,
  required String? Function(QuickStartGuideDestination) toolFor,
  required bool Function() isDesktopNavigationOpen,
  required VoidCallback openDesktopNavigation,
  required ValueChanged<int> selectTab,
  required ValueChanged<String> selectTool,
  required Widget Function(String) buildToolPage,
  required Future<void> Function(Widget) pushToolPreview,
  required Future<void> Function() showScreenshotPreview,
  Future<void> Function()? afterTool,
}) async {
  if (!context.mounted || !isAvailable(destination)) return;
  await closePreview();
  if (!context.mounted) return;

  final tabIndex = tabIndexFor(destination);
  if (tabIndex != null) {
    if (MediaQuery.sizeOf(context).width >= 900 && !isDesktopNavigationOpen()) {
      openDesktopNavigation();
    }
    selectTab(tabIndex);
    await WidgetsBinding.instance.endOfFrame;
    return;
  }

  if (destination == QuickStartGuideDestination.screenshotImport) {
    await showScreenshotPreview();
    return;
  }

  final tool = toolFor(destination);
  if (tool == null) return;
  final useDesktopLayout = MediaQuery.sizeOf(context).width >= 900;
  if (useDesktopLayout) {
    if (!isDesktopNavigationOpen()) openDesktopNavigation();
    selectTool(tool);
    await WidgetsBinding.instance.endOfFrame;
  } else {
    await pushToolPreview(buildToolPage(tool));
  }
  if (context.mounted && afterTool != null) await afterTool();
}


// Both workspace hosts use the same create-order exercise. Only the route
// presentation differs (native desktop can have a nested editor navigator).
Future<String?> createFirstWorkspaceGuideOrder({
  required BuildContext context,
  required OrderStore orderStore,
  required Future<void> Function() openOrders,
  required Widget Function() buildOrderPage,
  required Future<void> Function(Route<void>) pushOrderEditor,
  required ValueChanged<String?> onCreated,
}) async {
  await openOrders();
  if (!context.mounted) return null;

  final beforeIds = orderStore.orders.map((order) => order.id).toSet();
  await pushOrderEditor(
    MaterialPageRoute<void>(builder: (_) => buildOrderPage()),
  );
  if (!context.mounted) return null;

  final createdId = findNewGuideOrderId(beforeIds, orderStore);
  onCreated(createdId);
  await WidgetsBinding.instance.endOfFrame;
  return createdId;
}
