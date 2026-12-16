import 'package:flutter/material.dart';
import '../../../core/theme/guild_layered_material.dart';
import '../../orders/domain/queue_order.dart';
import 'money.dart';
import 'help_tooltip.dart';

class AdjustmentDialogResult {
  const AdjustmentDialogResult({
    required this.amount,
    required this.feeEnabled,
    this.pricingEnabled = false,
  });

  final double amount;
  final bool feeEnabled;
  final bool pricingEnabled;
}

AdjustmentDialogResult mergeAdjustmentEdit({
  required double baselineAmount,
  required bool baselineFeeEnabled,
  required AdjustmentDialogResult draft,
  required double currentAmount,
  required bool currentFeeEnabled,
  bool baselinePricingEnabled = false,
  bool currentPricingEnabled = false,
}) {
  final amountChanged = draft.amount != baselineAmount;
  final feeChanged = draft.feeEnabled != baselineFeeEnabled;
  final pricingChanged = draft.pricingEnabled != baselinePricingEnabled;

  final mergedAmount = amountChanged
      ? (currentAmount + (draft.amount - baselineAmount))
            .clamp(0, double.infinity)
            .toDouble()
      : currentAmount;

  return AdjustmentDialogResult(
    amount: mergedAmount,
    feeEnabled: feeChanged ? draft.feeEnabled : currentFeeEnabled,
    pricingEnabled: pricingChanged
        ? draft.pricingEnabled
        : currentPricingEnabled,
  );
}

class AdjustmentDetailRow extends StatelessWidget {
  const AdjustmentDetailRow({
    required this.label,
    required this.amount,
    required this.feeEnabled,
    required this.sign,
    required this.onTap,
    this.pricingEnabled = false,
    super.key,
  });

  final String label;
  final double amount;
  final bool feeEnabled;
  final bool pricingEnabled;
  final String sign;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final value = amount == 0
        ? '未设置'
        : [
            sign,
            '¥',
            formatMoney(amount),
            if (feeEnabled) '· 计手续费',
            if (pricingEnabled) '· 参与加价',
          ].join(' ');

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            SizedBox(
              width: 82,
              child: Text(
                label,
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
            ),
            Expanded(
              child: Text(
                value,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: colors.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

Future<AdjustmentDialogResult?> showAdjustmentDialog({
  required BuildContext context,
  required String label,
  required double amount,
  required bool feeEnabled,
  bool pricingEnabled = false,
  bool allowPricingParticipation = false,
}) {
  var input = amount == 0 ? '' : formatMoney(amount);
  var nextFeeEnabled = feeEnabled;
  var nextPricingEnabled = pricingEnabled;
  String? errorText;

  return showDialog<AdjustmentDialogResult>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          return GuildAlertDialog(
            scrollable: true,
            title: Text('设置$label'),
            content: SizedBox(
              width: 320,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    initialValue: input,
                    onChanged: (value) => input = value,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: '$label金额',
                      prefixText: '¥ ',
                      hintText: '0',
                      errorText: errorText,
                    ),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Row(
                      children: [
                        Flexible(child: Text('计手续费')),
                        SizedBox(width: 6),
                        InlineHelpTooltip(message: '按当前平台的手续费规则计算。'),
                      ],
                    ),
                    value: nextFeeEnabled,
                    onChanged: (value) {
                      setDialogState(() {
                        nextFeeEnabled = value ?? false;
                      });
                    },
                  ),
                  if (allowPricingParticipation)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Row(
                        children: [
                          Flexible(child: Text('参与加价计算')),
                          SizedBox(width: 6),
                          InlineHelpTooltip(
                            message: '×N 和 ±N% 会作用于这笔补款；固定金额加价不重复计算。',
                          ),
                        ],
                      ),
                      value: nextPricingEnabled,
                      onChanged: (value) {
                        setDialogState(() {
                          nextPricingEnabled = value ?? false;
                        });
                      },
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  final raw = input.trim();
                  final parsed = raw.isEmpty ? 0.0 : double.tryParse(raw);
                  if (parsed == null || !parsed.isFinite || parsed < 0) {
                    setDialogState(() {
                      errorText = '请输入有效的金额';
                    });
                    return;
                  }
                  Navigator.of(dialogContext).pop(
                    AdjustmentDialogResult(
                      amount: parsed,
                      feeEnabled: nextFeeEnabled,
                      pricingEnabled: nextPricingEnabled,
                    ),
                  );
                },
                child: const Text('确定'),
              ),
            ],
          );
        },
      );
    },
  );
}

Future<void> editCommissionAdjustment<T extends CommissionIncome>({
  required BuildContext context,
  required T original,
  required bool supplement,
  required T? Function() readCurrent,
  required void Function(T current, AdjustmentDialogResult adjustment) save,
}) async {
  final amount = supplement
      ? original.supplementAmount
      : original.deductionAmount;
  final fee = supplement
      ? original.supplementFeeEnabled
      : original.deductionFeeEnabled;
  final draft = await showAdjustmentDialog(
    context: context,
    label: supplement ? '补款' : '减款',
    amount: amount,
    feeEnabled: fee,
    pricingEnabled: supplement && original.supplementPricingEnabled,
    allowPricingParticipation: supplement,
  );
  if (!context.mounted || draft == null) return;
  final current = readCurrent();
  if (current == null) return;
  save(
    current,
    mergeAdjustmentEdit(
      baselineAmount: amount,
      baselineFeeEnabled: fee,
      baselinePricingEnabled: supplement && original.supplementPricingEnabled,
      draft: draft,
      currentAmount: supplement
          ? current.supplementAmount
          : current.deductionAmount,
      currentFeeEnabled: supplement
          ? current.supplementFeeEnabled
          : current.deductionFeeEnabled,
      currentPricingEnabled: supplement && current.supplementPricingEnabled,
    ),
  );
}
