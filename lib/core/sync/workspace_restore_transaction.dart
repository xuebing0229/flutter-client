import '../portability/app_backup_data.dart';
import '../../features/focus/state/focus_store.dart';
import '../../features/orders/data/node_presets.dart';
import '../../features/orders/state/order_store.dart';
import '../../features/products/state/product_store.dart';

Future<void> runWorkspaceRestoreTransaction({
  required Future<void> Function() applyWorkspace,
  required Future<void> Function() commitSyncHistory,
  required Future<void> Function() rollbackWorkspace,
}) async {
  try {
    await applyWorkspace();
    await commitSyncHistory();
  } catch (error, stackTrace) {
    await rollbackWorkspace();
    Error.throwWithStackTrace(error, stackTrace);
  }
}


/// Shared materialized workspace snapshot used for rollback. The native
/// implementation's preset snapshots and copied settings are preserved.
AppBackupData captureWorkspaceRestoreBaseline({
  required OrderStore orderStore,
  required ProductStore productStore,
  required NodePresetStore nodePresetStore,
  required FocusStore focusStore,
  required Map<String, dynamic> settings,
}) => AppBackupData.capture(
  orderStore: orderStore,
  productStore: productStore,
  nodePresetStore: nodePresetStore,
  focusStore: focusStore,
  settings: Map<String, dynamic>.from(settings),
);

/// Both applying an imported backup and rolling back use the same data/settings
/// order. Platform asset rollback can run between data and settings restoration.
Future<void> applyWorkspaceRestoreSnapshot({
  required AppBackupData snapshot,
  required OrderStore orderStore,
  required ProductStore productStore,
  required NodePresetStore nodePresetStore,
  required FocusStore focusStore,
  required Future<void> Function(Map<String, dynamic>) applySettings,
  Future<void> Function()? beforeSettings,
}) async {
  snapshot.restoreInto(
    orderStore: orderStore,
    productStore: productStore,
    nodePresetStore: nodePresetStore,
    focusStore: focusStore,
  );
  if (beforeSettings != null) await beforeSettings();
  await applySettings(snapshot.settings);
}
