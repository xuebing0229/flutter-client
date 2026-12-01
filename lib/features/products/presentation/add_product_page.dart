import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/features/app_feature_store.dart';
import '../../../core/finance/pricing_adjustments.dart';
import '../../../core/finance/pricing_preset_store.dart';
import '../../shared/presentation/detail_form_widgets.dart';
import '../../shared/presentation/pricing_preset_selector.dart';
import '../../shared/presentation/layout_spacing.dart';
import '../../orders/data/order_reference_image_store.dart';
import '../../orders/domain/queue_order.dart';
import '../../orders/presentation/order_reference_image_widgets.dart';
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

class _AddProductPageState extends State<AddProductPage> with CommissionDraftFields<AddProductPage> {
  final _referenceImageStore = OrderReferenceImageStore();
  final _referenceImages = <OrderReferenceImage>[];
  final _pricingAdjustments = <PricingAdjustment>[];
  late final PricingPresetStore _effectivePricingPresetStore;
  final _titleController = TextEditingController();
  final _priceController = TextEditingController();
  final _descriptionController = TextEditingController();

  ProductSaleType _saleType = ProductSaleType.single;
  late final String _draftProductId;
  bool _saved = false;
  bool _pickingReferenceImages = false;

  @override
  void initState() {
    super.initState();
    _effectivePricingPresetStore =
        widget.pricingPresetStore ?? PricingPresetStore();
    _draftProductId = 'product-${DateTime.now().microsecondsSinceEpoch}';
  }

  @override
  void dispose() {
    if (!_saved && _referenceImages.isNotEmpty) {
      unawaited(
        _referenceImageStore.deleteImages(
          accountId: widget.accountId,
          images: List<OrderReferenceImage>.from(_referenceImages),
        ),
      );
    }
    _titleController.dispose();
    _priceController.dispose();
    _descriptionController.dispose();
    if (widget.pricingPresetStore == null) {
      _effectivePricingPresetStore.dispose();
    }
    super.dispose();
  }


  Future<void> _addReferenceImages() async {
    if (_pickingReferenceImages) return;
    setState(() => _pickingReferenceImages = true);
    try {
      final imported = await _referenceImageStore.pickAndImport(
        accountId: widget.accountId,
        orderId: _draftProductId,
      );
      if (!mounted) {
        if (imported.isNotEmpty) {
          await _referenceImageStore.deleteImages(
            accountId: widget.accountId,
            images: imported,
          );
        }
        return;
      }
      if (imported.isNotEmpty) {
        setState(() => _referenceImages.addAll(imported));
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('添加参考图失败：$error'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _pickingReferenceImages = false);
    }
  }

  void _removeReferenceImage(OrderReferenceImage image) {
    setState(() {
      _referenceImages.removeWhere((item) => item.id == image.id);
    });
    unawaited(
      _referenceImageStore.deleteImages(
        accountId: widget.accountId,
        images: <OrderReferenceImage>[image],
      ),
    );
  }

  void _save() {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('请先填写图名'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final price = double.tryParse(_priceController.text.trim()) ?? 0;
    if (!price.isFinite || price < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('请输入有效的价格'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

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
          _pricingAdjustments.map((item) => item.snapshot()),
        ),
        deductionFeeEnabled: commissionPlatform.defaultAdjustmentFeeEnabled,
        description: _descriptionController.text.trim(),
        referenceImages: List<OrderReferenceImage>.unmodifiable(_referenceImages),
        defaultOrder: DateTime.now().microsecondsSinceEpoch,
      ),
    );
    _saved = true;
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
          TextButton(onPressed: _pickingReferenceImages ? null : _save, child: const Text('保存')),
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
          TextField(controller: _titleController),
          const SizedBox(height: 14),
          buildCommissionFields(
            priceController: _priceController,
            priceLabel: '原始稿价',
          ),
          const SizedBox(height: 14),
          PricingPresetSelector(
            store: _effectivePricingPresetStore,
            selected: _pricingAdjustments,
            onChanged: (value) => setState(() {
              _pricingAdjustments
                ..clear()
                ..addAll(value);
            }),
          ),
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
              images: _referenceImages,
              store: _referenceImageStore,
              editable: true,
              onAdd: _pickingReferenceImages
                  ? null
                  : () => unawaited(_addReferenceImages()),
              onRemove: _removeReferenceImage,
            ),
          ],
          const SizedBox(height: 14),
          const FormFieldLabel('描述'),
          TextField(
            controller: _descriptionController,
            minLines: 3,
            maxLines: 7,
            decoration: const InputDecoration(hintText: '成品内容、说明或备注'),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _pickingReferenceImages ? null : _save,
              icon: const Icon(Icons.check_rounded),
              label: const Text('保存'),
            ),
          ),
        ],
      ),
    );
  }
}
