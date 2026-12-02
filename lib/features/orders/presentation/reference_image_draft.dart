import 'dart:async';

import 'package:flutter/material.dart';

import '../data/order_reference_image_store.dart';
import '../domain/queue_order.dart';
import 'order_reference_image_widgets.dart';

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
    await pickDraftReferenceImages(
      store: draftReferenceImageStore,
      accountId: draftReferenceAccountId,
      entityId: draftReferenceEntityId,
      canAccept: () => acceptsDraftReferenceImages,
      isMounted: () => mounted,
      setPicking: (value) => setState(() => pickingDraftReferenceImages = value),
      onImported: (images) => setState(() {
        draftReferenceImages.addAll(images);
        _sessionAddedImages.addAll(images);
      }),
      onError: (error) => showReferenceImageImportError(context, error),
    );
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


/// Existing editors reload their own business fields, but share the session lifecycle.
mixin ExistingReferenceImageDraft<T extends StatefulWidget>
    on State<T>, ReferenceImageDraft<T> {
  bool editingExistingDraft = false;
  void reloadExistingDraft();

  @override
  bool get acceptsDraftReferenceImages => mounted && editingExistingDraft;

  void startExistingDraftEditing() {
    commitDraftReferenceImages();
    reloadExistingDraft();
    setState(() => editingExistingDraft = true);
  }

  Future<void> cancelExistingDraftEditing() async {
    await discardDraftReferenceImages();
    if (!mounted) return;
    reloadExistingDraft();
    setState(() => editingExistingDraft = false);
  }

  List<Widget> buildExistingDraftActions({required Future<void> Function() onSave}) => [
              if (!editingExistingDraft)
                IconButton(
                  tooltip: '编辑',
                  onPressed: startExistingDraftEditing,
                  icon: const Icon(Icons.edit_outlined),
                )
              else ...[
                IconButton(
                  tooltip: '取消编辑',
                  onPressed: pickingDraftReferenceImages
                      ? null
                      : () => unawaited(cancelExistingDraftEditing()),
                  icon: const Icon(Icons.close_rounded),
                ),
                IconButton(
                  tooltip: '保存',
                  onPressed: pickingDraftReferenceImages
                      ? null
                      : () => unawaited(onSave()),
                  icon: const Icon(Icons.check_rounded),
                ),
              ],
              const SizedBox(width: 6),
  ];

  void finishExistingDraftEditing() {
    commitDraftReferenceImages();
    setState(() => editingExistingDraft = false);
  }
}
