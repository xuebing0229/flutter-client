import 'package:flutter/material.dart';
import '../../shared/presentation/money.dart';

import '../../shared/presentation/summary_card_widgets.dart';
import '../domain/finished_product.dart';

class ProductOverviewSummaryCard extends StatelessWidget {
  const ProductOverviewSummaryCard({
    required this.product,
    required this.onTap,
    this.onLongPress,
    super.key,
  });

  static const double designWidth = 132;
  static const double designHeight = 116;
  static const double aspectRatio = designWidth / designHeight;

  final FinishedProduct product;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return FittedBox(
      fit: BoxFit.fill,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: designWidth,
          maxWidth: designWidth,
          minHeight: designHeight,
        ),
        child: SummaryCardSurface(
          compact: true,
          onTap: onTap,
          onLongPress: onLongPress,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  children: [
                    SummaryTag(text: product.platform.label, compact: true),
                    const SizedBox(width: 5),
                    SummaryTag(text: product.saleType.label, compact: true),
                  ],
                ),
              ),
              const SizedBox(height: 7),
              Text(
                product.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Icon(
                    Icons.sell_outlined,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '售出 ${product.soldCount}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
class ProductSummaryCard extends StatelessWidget {
  const ProductSummaryCard({
    required this.product,
    required this.onTap,
    this.onLongPress,
    this.onMarkSold,
    this.saleTime,
    this.showPlatform = true,
    this.compact = false,
    this.hasSyncConflict = false,
    super.key,
  });

  final FinishedProduct product;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onMarkSold;
  final DateTime? saleTime;
  final bool showPlatform;
  final bool compact;
  final bool hasSyncConflict;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SummaryCardSurface(
      compact: compact,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (compact) ...[
                CompactSummaryHeader(
                  platform: showPlatform ? product.platform.label : null,
                  pinned: product.isPinned,
                  hasSyncConflict: hasSyncConflict,
                ),
                const SizedBox(height: 10),
                Text(
                  product.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ] else
                Row(
                  children: [
                    if (showPlatform) ...[
                      SummaryTag(text: product.platform.label),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Text(
                        product.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (hasSyncConflict) ...[
                      const SizedBox(width: 8),
                      const SummarySyncConflictDot(),
                    ],
                    if (product.isPinned) ...[
                      const SizedBox(width: 8),
                      Icon(
                        Icons.push_pin_rounded,
                        size: 18,
                        color: colors.primary,
                      ),
                    ],
                  ],
                ),
              SizedBox(height: compact ? 10 : 14),
              Divider(height: 1, color: colors.outlineVariant),
              SizedBox(height: compact ? 9 : 13),
              SummaryMetaItem(
                icon: product.saleType == ProductSaleType.single
                    ? Icons.looks_one_outlined
                    : Icons.repeat_rounded,
                label: product.saleType.label,
                compact: compact,
              ),
              SizedBox(height: compact ? 7 : 9),
              SummaryMetaItem(
                icon: Icons.sell_outlined,
                label: product.saleStatusLabel,
                compact: compact,
              ),
              if (saleTime != null) ...[
                SizedBox(height: compact ? 7 : 9),
                SummaryMetaItem(
                  icon: Icons.schedule_rounded,
                  label: '本次售出 ${_formatSaleTime(saleTime!)}',
                  compact: compact,
                ),
              ],
              SizedBox(height: compact ? 7 : 9),
              SummaryMetaItem(
                icon: Icons.payments_outlined,
                label: product.price == 0
                    ? '未定价'
                    : '实收 ¥ ${formatMoney(product.realIncome)}',
                compact: compact,
              ),
              if (onMarkSold != null) ...[
                SizedBox(height: compact ? 10 : 12),
                ResponsiveCardActionButton(
                  compact: compact,
                  onPressed: onMarkSold!,
                  icon: Icons.sell_outlined,
                  label: '售出',
                ),
              ],
        ],
      ),
    );
  }
}


String _formatSaleTime(DateTime value) {
  String two(int number) => number.toString().padLeft(2, '0');
  return '${two(value.hour)}:${two(value.minute)}';
}
