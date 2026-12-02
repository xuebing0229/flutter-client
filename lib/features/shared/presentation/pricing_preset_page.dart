import 'package:flutter/material.dart';
import 'collection_widgets.dart';
import 'preset_list_page.dart';

import '../../../core/finance/pricing_adjustments.dart';
import '../../../core/finance/pricing_preset_store.dart';
import 'layout_spacing.dart';

class PricingPresetPage extends StatelessWidget {
  const PricingPresetPage({required this.store, super.key});

  final PricingPresetStore store;

  Future<void> _openEditor(
    BuildContext context, {
    PricingAdjustment? preset,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _PricingPresetEditorPage(
          store: store,
          preset: preset,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PresetListPage<PricingAdjustment>(
    title: '加价预设',
    createLabel: '新建',
    emptyMessage: '暂无加价预设',
    store: store,
    presets: () => store.presets,
    name: (preset) => preset.name,
    subtitle: (preset) => Text(preset.formulaLabel),
    onOpen: (context, preset) => _openEditor(context, preset: preset),
  );
}

class _PricingPresetEditorPage extends StatefulWidget {
  const _PricingPresetEditorPage({required this.store, this.preset});

  final PricingPresetStore store;
  final PricingAdjustment? preset;

  @override
  State<_PricingPresetEditorPage> createState() =>
      _PricingPresetEditorPageState();
}

enum _PricingPresetKind { multiplier, percent, fixed }

class _PricingPresetEditorPageState extends State<_PricingPresetEditorPage> {
  late final TextEditingController _nameController;
  late final TextEditingController _multiplierController;
  late final TextEditingController _percentController;
  late final TextEditingController _fixedController;
  late _PricingPresetKind _kind;

  bool get _isNew => widget.preset == null;

  @override
  void initState() {
    super.initState();
    final preset = widget.preset;
    _kind = _kindForPreset(preset);
    _nameController = TextEditingController(text: preset?.name ?? '');
    _multiplierController = TextEditingController(
      text: preset == null || preset.multiplier == 1
          ? ''
          : formatPricingNumber(preset.multiplier),
    );
    _percentController = TextEditingController(
      text: preset == null || preset.percent == 0
          ? ''
          : formatPricingNumber(preset.percent),
    );
    _fixedController = TextEditingController(
      text: preset == null || preset.fixedAmount == 0
          ? ''
          : formatPricingNumber(preset.fixedAmount),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _multiplierController.dispose();
    _percentController.dispose();
    _fixedController.dispose();
    super.dispose();
  }

  _PricingPresetKind _kindForPreset(PricingAdjustment? preset) {
    if (preset == null) return _PricingPresetKind.multiplier;
    if ((preset.multiplier - 1).abs() > 0.0000001) {
      return _PricingPresetKind.multiplier;
    }
    if (preset.percent.abs() > 0.0000001) {
      return _PricingPresetKind.percent;
    }
    if (preset.fixedAmount.abs() > 0.0000001) {
      return _PricingPresetKind.fixed;
    }
    return _PricingPresetKind.multiplier;
  }

  double? _number(TextEditingController controller, {double? empty}) {
    final raw = controller.text.trim();
    if (raw.isEmpty) return empty;
    return double.tryParse(raw);
  }

  void _message(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  void _save() {
    final name = _nameController.text.trim();
    final multiplier = _kind == _PricingPresetKind.multiplier
        ? _number(_multiplierController)
        : 1.0;
    final percent = _kind == _PricingPresetKind.percent
        ? _number(_percentController)
        : 0.0;
    final fixed = _kind == _PricingPresetKind.fixed
        ? _number(_fixedController)
        : 0.0;

    if (name.isEmpty) {
      _message('请填写预设名称');
      return;
    }
    if (multiplier == null ||
        percent == null ||
        fixed == null ||
        !multiplier.isFinite ||
        !percent.isFinite ||
        !fixed.isFinite ||
        multiplier < 0) {
      _message('请输入有效的加价数值');
      return;
    }
    if (_kind == _PricingPresetKind.percent && percent < -100) {
      _message('百分比不能低于 -100%');
      return;
    }

    widget.store.upsert(
      PricingAdjustment(
        id: widget.preset?.id ??
            'pricing-${DateTime.now().microsecondsSinceEpoch}',
        name: name,
        multiplier: multiplier,
        percent: percent,
        fixedAmount: fixed,
      ),
    );
    Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final preset = widget.preset;
    if (preset == null) return;
    final confirmed = await confirmDeleteDialog(
      context: context,
      title: '删除加价预设？',
      message: '已经套用到排单或成品里的规则是快照，不会跟着被删除。',
    );
    if (confirmed != true || !mounted) return;
    widget.store.remove(preset.id);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final preview = PricingAdjustment(
      id: 'preview',
      name: '预览',
      multiplier: _kind == _PricingPresetKind.multiplier
          ? (_number(_multiplierController, empty: 1) ?? 1)
          : 1,
      percent: _kind == _PricingPresetKind.percent
          ? (_number(_percentController, empty: 0) ?? 0)
          : 0,
      fixedAmount: _kind == _PricingPresetKind.fixed
          ? (_number(_fixedController, empty: 0) ?? 0)
          : 0,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? '新建加价预设' : '编辑加价预设'),
        actions: [
          if (!_isNew)
            IconButton(
              tooltip: '删除',
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          TextButton(onPressed: _save, child: const Text('保存')),
          const SizedBox(width: 6),
        ],
      ),
      body: ListView(
        padding: AppLayoutSpacing.pageScrollPadding(
          context,
          left: 18,
          top: 12,
          right: 18,
        ),
        children: [
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: '名称',
              hintText: '例如：商用 / 加急 / 复杂背景',
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            '计价方式',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          SegmentedButton<_PricingPresetKind>(
            segments: const [
              ButtonSegment(
                value: _PricingPresetKind.multiplier,
                label: Text('倍率'),
              ),
              ButtonSegment(
                value: _PricingPresetKind.percent,
                label: Text('百分比'),
              ),
              ButtonSegment(
                value: _PricingPresetKind.fixed,
                label: Text('固定金额'),
              ),
            ],
            selected: <_PricingPresetKind>{_kind},
            showSelectedIcon: false,
            onSelectionChanged: (value) {
              setState(() => _kind = value.single);
            },
          ),
          const SizedBox(height: 16),
          if (_kind == _PricingPresetKind.multiplier)
            TextField(
              controller: _multiplierController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: '倍率',
                prefixText: '× ',
                hintText: '例如 2',
              ),
              onChanged: (_) => setState(() {}),
            ),
          if (_kind == _PricingPresetKind.percent)
            TextField(
              controller: _percentController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: const InputDecoration(
                labelText: '百分比',
                suffixText: '%',
                hintText: '例如 20 或 -10',
              ),
              onChanged: (_) => setState(() {}),
            ),
          if (_kind == _PricingPresetKind.fixed)
            TextField(
              controller: _fixedController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: const InputDecoration(
                labelText: '固定金额',
                prefixText: '¥ ',
                hintText: '例如 100 或 -50',
              ),
              onChanged: (_) => setState(() {}),
            ),
          const SizedBox(height: 20),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('计算预览'),
            subtitle: Text(preview.formulaLabel),
          ),
        ],
      ),
    );
  }
}
