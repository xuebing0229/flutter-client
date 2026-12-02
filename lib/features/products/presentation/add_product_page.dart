import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/features/app_feature_store.dart';
import '../../../core/finance/pricing_adjustments.dart';
import '../../../core/finance/pricing_preset_store.dart';
import '../../shared/presentation/detail_form_widgets.dart';
import '../../shared/presentation/layout_spacing.dart';
import '../../orders/domain/queue_order.dart';
import '../../orders/presentation/order_reference_image_widgets.dart';
import '../../orders/presentation/reference_image_draft.dart';
import '../domain/finished_product.dart';
import '../state/product_store.dart';

class AddProductPage extends StatefulWidget {
  const AddProductPage({
    required this.accountId,
    required this.store,
    required this.featureStore,
    this.pricingPresetStore,
    super.key,
  });

  final String accountId;
  final ProductStore store;
  final PricingPresetStore? pricingPresetStore;
  final AppFeatureStore featureStore;

  @override
  State<AddProductPage> createState() => _AddProductPageState();
}

class _AddProductPageState extends State<AddProductPage> with CommissionDraftFields<AddProductPage>, ReferenceImageDraft<AddProductPage> {
  @override
  PricingPresetStore? get suppliedDraftPricingPresetStore => widget.pricingPresetStore;

  @override
  String get draftReferenceAccountId => widget.accountId;

  @override
  String get draftReferenceEntityId => _draftProductId;


  ProductSaleType _saleType = ProductSaleType.single;
  late final String _draftProductId;

  @override
  void initState() {
    super.initState();
    _draftProductId = 'product-${DateTime.now().microsecondsSinceEpoch}';
  }



  void _save() {
    final title = draftTitleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('请先填写图名'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final price = readCommissionPrice(context, draftPriceController);
    if (price == null) return;

    widget.store.addProduct(
      FinishedProduct(
        id: _draftProductId,
        title: title,
        platform: commissionPlatform,
        saleType: _saleType,
        price: price,
        feeEnabled: commissionFeeEnabled,
        huajiaLoveLevel: commissionLoveLevel,
        onlinePercent: commissionOnlinePercent,
        supplementFeeEnabled: commissionPlatform.defaultAdjustmentFeeEnabled,
        pricingAdjustments: List<PricingAdjustment>.unmodifiable(
          draftPricingAdjustments.map((item) => item.snapshot()),
        ),
        deductionFeeEnabled: commissionPlatform.defaultAdjustmentFeeEnabled,
        description: draftDescriptionController.text.trim(),
        referenceImages: List<OrderReferenceImage>.unmodifiable(draftReferenceImages),
        defaultOrder: DateTime.now().microsecondsSinceEpoch,
      ),
    );
    commitDraftReferenceImages();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '新增成品',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          TextButton(onPressed: pickingDraftReferenceImages ? null : _save, child: const Text('保存')),
          const SizedBox(width: 6),
        ],
      ),
      body: ListView(
        padding: AppLayoutSpacing.pageScrollPadding(
          context,
          left: 18,
          top: 8,
          right: 18,
        ),
        children: [
          const FormFieldLabel('图名'),
          TextField(controller: draftTitleController),
          const SizedBox(height: 14),
          buildCommissionFields(
            priceController: draftPriceController,
            priceLabel: '原始稿价',
          ),
          const SizedBox(height: 14),
          buildDraftPricingSelector(),
          const SizedBox(height: 14),
          const FormFieldLabel('售卖方式'),
          SegmentedButton<ProductSaleType>(
            segments: const [
              ButtonSegment(value: ProductSaleType.single, label: Text('单次售卖')),
              ButtonSegment(
                value: ProductSaleType.multiple,
                label: Text('多次售卖'),
              ),
            ],
            selected: {_saleType},
            onSelectionChanged: (value) {
              setState(() => _saleType = value.first);
            },
          ),
          if (widget.featureStore.referenceImages) ...[
            const SizedBox(height: 14),
            OrderReferenceImagesSection(
              accountId: widget.accountId,
              images: draftReferenceImages,
              store: draftReferenceImageStore,
              editable: true,
              onAdd: pickingDraftReferenceImages
                  ? null
                  : () => unawaited(addDraftReferenceImages()),
              onRemove: removeDraftReferenceImage,
            ),
          ],
          const SizedBox(height: 14),
          const FormFieldLabel('描述'),
          TextField(
            controller: draftDescriptionController,
            minLines: 3,
            maxLines: 7,
            decoration: const InputDecoration(hintText: '成品内容、说明或备注'),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: pickingDraftReferenceImages ? null : _save,
              icon: const Icon(Icons.check_rounded),
              label: const Text('保存'),
            ),
          ),
        ],
      ),
    );
  }
}
