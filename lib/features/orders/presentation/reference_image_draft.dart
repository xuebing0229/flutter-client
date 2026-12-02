import 'dart:async';

import 'package:flutter/material.dart';
import '../../../core/user_error_message.dart';

import '../data/order_reference_image_store.dart';
import '../domain/queue_order.dart';
import 'order_reference_image_widgets.dart';

/// Shared reference-image draft lifecycle for new and existing orders/products.
/// Only images imported by the current draft are deleted on cancellation.
mixin ReferenceImageDraft<T extends StatefulWidget> on State<T> {
  final draftReferenceImageStore = OrderReferenceImageStore();
  final draftReferenceImages = <OrderReferenceImage>[];
  final _sessionAddedImages = <OrderReferenceImage>[];
  bool pickingDraftReferenceImages = false;

  String get draftReferenceAccountId;
  String get draftReferenceEntityId;
  bool get acceptsDraftReferenceImages => mounted;

  void loadDraftReferenceImages(Iterable<OrderReferenceImage> images) {
    draftReferenceImages
      ..clear()
      ..addAll(images);
  }

  void commitDraftReferenceImages() => _sessionAddedImages.clear();

  Future<void> discardDraftReferenceImages() async {
    final added = List<OrderReferenceImage>.from(_sessionAddedImages);
    _sessionAddedImages.clear();
    if (added.isNotEmpty) {
      await draftReferenceImageStore.deleteImages(
        accountId: draftReferenceAccountId,
        images: added,
      );
    }
  }

  Future<void> addDraftReferenceImages() async {
    if (pickingDraftReferenceImages) return;
    final accountId = draftReferenceAccountId;
    setState(() => pickingDraftReferenceImages = true);
    try {
      final imported = await draftReferenceImageStore.pickAndImport(
        accountId: accountId,
        orderId: draftReferenceEntityId,
      );
      if (!acceptsDraftReferenceImages) {
        if (imported.isNotEmpty) {
          await draftReferenceImageStore.deleteImages(
            accountId: accountId, images: imported,
          );
        }
        return;
      }
      if (imported.isNotEmpty) {
        setState(() {
          draftReferenceImages.addAll(imported);
          _sessionAddedImages.addAll(imported);
        });
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(userErrorMessage(error, action: '添加参考图失败')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => pickingDraftReferenceImages = false);
    }
  }

  void removeDraftReferenceImage(OrderReferenceImage image) {
    setState(() {
      draftReferenceImages.removeWhere((item) => item.id == image.id);
    });
    final addedIndex = _sessionAddedImages.indexWhere(
      (item) => item.id == image.id,
    );
    if (addedIndex != -1) {
      final added = _sessionAddedImages.removeAt(addedIndex);
      unawaited(
        draftReferenceImageStore.deleteImages(
          accountId: draftReferenceAccountId,
          images: <OrderReferenceImage>[added],
        ),
      );
    }
  }

  Widget buildDraftReferenceImagesSection() => OrderReferenceImagesSection(
    accountId: draftReferenceAccountId,
    images: draftReferenceImages,
    store: draftReferenceImageStore,
    editable: true,
    onAdd: pickingDraftReferenceImages
        ? null
        : () => unawaited(addDraftReferenceImages()),
    onRemove: removeDraftReferenceImage,
  );

  @override
  void dispose() {
    unawaited(discardDraftReferenceImages());
    super.dispose();
  }
}
