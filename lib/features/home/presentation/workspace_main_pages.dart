import 'package:flutter/material.dart';

import '../../../core/features/app_feature_store.dart';
import '../../../core/finance/pricing_preset_store.dart';
import '../../../core/sync/sync_coordinator_view.dart';
import '../../orders/data/node_presets.dart';
import '../../orders/presentation/order_queue_page.dart';
import '../../orders/presentation/order_detail_page.dart';
import '../../orders/state/order_store.dart';
import '../../products/presentation/product_page.dart';
import '../../products/state/product_store.dart';
import '../../schedule/presentation/schedule_page.dart';
import '../../shared/domain/receipt_style_store.dart';
import '../../shared/domain/collection_view_preferences.dart';
import '../../shared/presentation/spotlight_guide.dart';
import '../../statistics/presentation/statistics_page.dart';

Widget buildWorkspaceMainPage({
  required String id,
  required String accountId,
  required OrderStore orderStore,
  required ProductStore productStore,
  required NodePresetStore nodePresetStore,
  required PricingPresetStore pricingPresetStore,
  required ReceiptStyleStore receiptStyleStore,
  required AppFeatureStore featureStore,
  required SyncCoordinatorView syncCoordinator,
  required CollectionViewPreferences Function() readViews,
  required ValueChanged<CollectionViewPreferences> onViewsChanged,
  QuickStartGuideTargets? guideTargets,
  String? guideOrderId,
}) {
  final views = readViews();
  void update(CollectionViewPreferences Function(CollectionViewPreferences) change) {
    final current = readViews();
    final next = change(current);
    if (next != current) onViewsChanged(next);
  }
  return switch (id) {
    'products' => ProductPage(
        accountId: accountId,
        store: productStore,
        pricingPresetStore: pricingPresetStore,
        receiptStyleStore: receiptStyleStore,
        featureStore: featureStore,
        syncCoordinator: syncCoordinator,
        cardView: views.productCardView,
        onCardViewChanged: (value) => update((current) => current.copyWith(productCardView: value)),
        overviewView: views.productOverviewView,
        onOverviewViewChanged: (value) => update((current) => current.copyWith(productOverviewView: value)),
        overviewColumns: views.productOverviewColumns,
        onOverviewColumnsChanged: (value) => update((current) => current.copyWith(productOverviewColumns: value)),
        sortModeName: views.productSortMode,
        onSortModeChanged: (value) => update((current) => current.copyWith(productSortMode: value)),
      ),
    'schedule' => SchedulePage(
        accountId: accountId,
        store: orderStore,
        productStore: productStore,
        nodePresetStore: nodePresetStore,
        featureStore: featureStore,
      ),
    'statistics' => StatisticsPage(
        store: orderStore,
        productStore: productStore,
      ),
    _ => OrderQueuePage(
        accountId: accountId,
        store: orderStore,
        nodePresetStore: nodePresetStore,
        pricingPresetStore: pricingPresetStore,
        receiptStyleStore: receiptStyleStore,
        featureStore: featureStore,
        syncCoordinator: syncCoordinator,
        cardView: views.orderCardView,
        onCardViewChanged: (value) => update((current) => current.copyWith(orderCardView: value)),
        overviewView: views.orderOverviewView,
        onOverviewViewChanged: (value) => update((current) => current.copyWith(orderOverviewView: value)),
        overviewColumns: views.orderOverviewColumns,
        onOverviewColumnsChanged: (value) => update((current) => current.copyWith(orderOverviewColumns: value)),
        sortModeName: views.orderSortMode,
        onSortModeChanged: (value) => update((current) => current.copyWith(orderSortMode: value)),
        deadlineOverviewHours: views.orderDeadlineOverviewHours,
        onDeadlineOverviewHoursChanged: (value) => update((current) => current.copyWith(orderDeadlineOverviewHours: value)),
        guideTargets: guideTargets,
        guideOrderId: guideOrderId,
      ),
  };
}


Future<void> openWorkspaceFocusOrder({
  required BuildContext context,
  required String accountId,
  required OrderStore orderStore,
  required String orderId,
  required NodePresetStore nodePresetStore,
  required PricingPresetStore pricingPresetStore,
  required ReceiptStyleStore receiptStyleStore,
  required AppFeatureStore featureStore,
}) async {
  if (!context.mounted || !orderStore.contains(orderId)) return;
  await Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => OrderDetailPage(
      accountId: accountId,
      store: orderStore,
      orderId: orderId,
      nodePresetStore: nodePresetStore,
      pricingPresetStore: pricingPresetStore,
      receiptStyleStore: receiptStyleStore,
      featureStore: featureStore,
    ),
  ));
}
