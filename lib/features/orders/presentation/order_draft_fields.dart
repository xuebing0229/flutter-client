import 'package:flutter/material.dart';

import '../../../core/features/app_feature_store.dart';
import '../../shared/presentation/detail_form_widgets.dart';
import '../domain/queue_order.dart';
import 'order_tags_editor.dart';
import 'reference_image_draft.dart';

mixin OrderDraftFields<T extends StatefulWidget>
    on State<T>, CommissionDraftFields<T>, ReferenceImageDraft<T> {
  late String draftNodeId;
  bool draftNodeTouched = false;
  List<String> draftTags = [];

  void loadOrderDraftFields(QueueOrder order) {
    draftNodeId = order.currentNodeId;
    // Only a choice in this editing session counts as starting work.
    draftNodeTouched = false;
    draftTags = List.of(order.tags);
  }

  List<Widget> buildOrderDraftFields({
    required NodePreset preset,
    required AppFeatureStore features,
    required Iterable<QueueOrder> orders,
    String? saveLabel,
    VoidCallback? onSave,
  }) => [
    const FormFieldLabel('当前节点'),
    OrderNodeChoices(
      preset: preset,
      currentNodeId: draftNodeId,
      onChanged: (nodeId) => setState(() {
        draftNodeId = nodeId;
        draftNodeTouched = true;
      }),
    ),
    if (features.referenceImages) ...[
      const SizedBox(height: 14),
      buildDraftReferenceImagesSection(),
    ],
    if (features.customTags) ...[
      const SizedBox(height: 14),
      OrderTagsEditor(
        selectedTags: draftTags,
        availableTags: orders.expand((order) => order.tags),
        onChanged: (tags) => setState(() => draftTags = tags),
      ),
    ],
    const SizedBox(height: 14),
    buildDraftDescription('订单内容、要求或备注'),
    if (saveLabel != null && onSave != null) ...[
      const SizedBox(height: 20),
      buildDraftSaveButton(
        label: saveLabel,
        onPressed: pickingDraftReferenceImages ? null : onSave,
      ),
    ],
  ];
}
