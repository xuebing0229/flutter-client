import 'package:flutter/material.dart';

import '../data/order_reference_image_store.dart';
import '../domain/queue_order.dart';

/// Original order-editor picker lifecycle shared with product editors.
Future<void> pickDraftReferenceImages({
  required OrderReferenceImageStore store,
  required String accountId,
  required String entityId,
  required bool Function() canAccept,
  required bool Function() isMounted,
  required void Function(bool) setPicking,
  required void Function(List<OrderReferenceImage>) onImported,
  required void Function(Object) onError,
}) async {
  setPicking(true);
  try {
    final imported = await store.pickAndImport(
      accountId: accountId, orderId: entityId,
    );
    if (!canAccept()) {
      if (imported.isNotEmpty) {
        await store.deleteImages(accountId: accountId, images: imported);
      }
      return;
    }
    if (imported.isNotEmpty) onImported(imported);
  } catch (error) {
    if (isMounted()) onError(error);
  } finally {
    if (isMounted()) setPicking(false);
  }
}

void showReferenceImageImportError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text('添加参考图失败：$error'),
      behavior: SnackBarBehavior.floating,
    ),
  );
}
