import 'package:flutter/material.dart';

import '../../../core/theme/app_ui_style.dart';
import '../../../core/theme/guild_edition.dart';
import '../../../core/theme/guild_visual_theme.dart';

class SummaryCardSurface extends StatelessWidget {
  const SummaryCardSurface({
    required this.compact,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.padding,
    super.key,
  });

  final bool compact;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  EdgeInsetsGeometry get _contentPadding => padding ??
      EdgeInsets.fromLTRB(
        compact ? 12 : 18,
        compact ? 12 : 16,
        compact ? 12 : 18,
        compact ? 12 : 16,
      );

  @override
  Widget build(BuildContext context) {
    final style = GuildStyleTheme.of(context);
    if (style.isClassic) {
      return _buildClassic(context);
    }

    final radius = style.cardBorderRadius;
    final edition = GuildEditionScope.maybeOf(context)?.edition;
    return GuildStyledSurface(
      role: GuildSurfaceRole.content,
      borderRadius: radius,
      backdropAvailable: style.isGlass,
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          onLongPress: onLongPress,
          child: CustomPaint(
            painter: edition == null ? null : _EditionCardMarks(edition),
            child: Padding(padding: _contentPadding, child: child),
          ),
        ),
      ),
    );
  }

  Widget _buildClassic(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    const radius = 20.0;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.21 : 0.075),
            blurRadius: 13,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(radius),
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: Color.alphaBlend(
                  colors.primary.withValues(alpha: dark ? 0.35 : 0.27),
                  colors.outlineVariant,
                ),
                width: 1,
              ),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    colors.primary.withValues(alpha: dark ? 0.035 : 0.022),
                    colors.surface,
                  ),
                  colors.surface,
                ],
              ),
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(radius - 4),
                          border: Border.all(
                            color: colors.primary.withValues(
                              alpha: dark ? 0.19 : 0.14,
                            ),
                            width: 0.7,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: _contentPadding,
                  child: child,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Painted inside the existing padding so the measured text width stays
// identical across themes, including multi-column order rows.
class _EditionCardMarks extends CustomPainter {
  const _EditionCardMarks(this.edition);
  final GuildEdition edition;

  @override
  void paint(Canvas canvas, Size size) {
    final colors = edition.colors;
    final pen = Paint()..color = colors.primary;
    final w = size.width;
    final h = size.height;
    switch (edition) {
      case GuildEdition.press:
        canvas.drawRect(Rect.fromLTWH(0, 1, 3, h - 2), pen);
        pen.color = colors.border;
        for (double y = 6; y + 3 < h; y += 6) {
          canvas.drawLine(Offset(w - 5, y), Offset(w - 5, y + 3), pen);
        }
      case GuildEdition.cyanotype:
        pen.color = colors.primary.withValues(alpha: .055);
        for (double x = 8; x < w; x += 16) {
          canvas.drawLine(Offset(x, 0), Offset(x, h), pen);
        }
        for (double y = 8; y < h; y += 16) {
          canvas.drawLine(Offset(0, y), Offset(w, y), pen);
        }
        pen..color = colors.primary..strokeWidth = 2;
        canvas.drawLine(const Offset(1, 1), const Offset(13, 1), pen);
        canvas.drawLine(const Offset(1, 1), const Offset(1, 13), pen);
        canvas.drawLine(Offset(w - 1, h - 1), Offset(w - 13, h - 1), pen);
        canvas.drawLine(Offset(w - 1, h - 1), Offset(w - 1, h - 13), pen);
      case GuildEdition.night:
        pen..strokeWidth = 3..strokeCap = StrokeCap.round;
        canvas.drawLine(const Offset(14, 1.5), Offset(w * .26, 1.5), pen);
        pen.color = colors.accent;
        canvas.drawLine(Offset(w * .26 + 6, 1.5), Offset(w * .26 + 11, 1.5), pen);
    }
  }

  @override
  bool shouldRepaint(_EditionCardMarks oldDelegate) => oldDelegate.edition != edition;
}

class CompactSummaryHeader extends StatelessWidget {
  const CompactSummaryHeader({
    required this.platform,
    required this.pinned,
    required this.hasSyncConflict,
    super.key,
  });

  final String? platform;
  final bool pinned;
  final bool hasSyncConflict;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: platform == null
            ? const SizedBox.shrink()
            : FittedBox(
                alignment: Alignment.centerLeft,
                fit: BoxFit.scaleDown,
                child: SummaryTag(text: platform!, compact: true),
              ),
      ),
      if (hasSyncConflict) ...[
        const SummarySyncConflictDot(),
        const SizedBox(width: 7),
      ],
      if (pinned)
        Icon(Icons.push_pin_rounded, size: 16, color: Theme.of(context).colorScheme.primary),
    ],
  );
}

class SummaryTag extends StatelessWidget {
  const SummaryTag({
    required this.text,
    this.compact = false,
    super.key,
  });

  final String text;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final style = GuildStyleTheme.of(context);
    final edition = GuildEditionScope.maybeOf(context)?.edition;
    final ink = switch (edition) {
      GuildEdition.press || GuildEdition.cyanotype => colors.primary,
      GuildEdition.night => colors.secondary,
      null => colors.onSecondaryContainer,
    };
    final radius = style.isClassic
        ? BorderRadius.circular(8)
        : BorderRadius.circular(
            style.style == AppUiStyle.clay ? 12 : style.radius,
          );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: edition == null ? colors.secondaryContainer : ink.withValues(alpha: .08),
        borderRadius: radius,
        border: !style.isClassic && style.borderWidth > 0
            ? Border.all(
                color: edition == null ? style.borderColor : ink.withValues(alpha: .45),
                width: style.borderWidth.clamp(0.8, 2.0),
              )
            : null,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 7 : 9,
          vertical: compact ? 4 : 5,
        ),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: (compact
                  ? Theme.of(context).textTheme.labelSmall
                  : Theme.of(context).textTheme.labelMedium)
              ?.copyWith(
            color: ink,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class SummaryMetaItem extends StatelessWidget {
  const SummaryMetaItem({
    required this.icon,
    required this.label,
    this.compact = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Row(
      children: [
        Icon(
          icon,
          size: compact ? 15 : 18,
          color: colors.onSurfaceVariant,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: (compact
                    ? Theme.of(context).textTheme.bodySmall
                    : Theme.of(context).textTheme.bodyMedium)
                ?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// Keeps card actions on one line without changing the user's text scale.
///
/// First trims the horizontal insets, then hides the decorative icon if needed.
/// The card grid can consult [minimumCardWidth] to fall back to one column
/// when the label itself no longer fits in a half-width card.
class ResponsiveCardActionButton extends StatelessWidget {
  const ResponsiveCardActionButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.compact = false,
    super.key,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool compact;

  static double _labelWidth(BuildContext context, String label) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: Theme.of(context).textTheme.labelLarge,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  /// Minimum outer width of a compact card containing this action.
  static double minimumCardWidth(BuildContext context, String label) =>
      _labelWidth(context, label) + 34; // 24 card + 8 button + 2 borders

  @override
  Widget build(BuildContext context) {
    final labelWidth = _labelWidth(context, label);
    final roomyInset = compact ? 12.0 : 16.0;
    final tightInset = compact ? 4.0 : 10.0;
    final iconSize = compact ? 18.0 : 20.0;
    final iconGap = compact ? 4.0 : 8.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final iconWithRoomyInsets =
            labelWidth + iconSize + iconGap + 2 * roomyInset <=
            constraints.maxWidth;
        final iconWithTightInsets =
            labelWidth + iconSize + iconGap + 2 * tightInset <=
            constraints.maxWidth;
        final showIcon = iconWithRoomyInsets || iconWithTightInsets;
        final horizontalInset = iconWithRoomyInsets ||
                (!showIcon && labelWidth + 2 * roomyInset <= constraints.maxWidth)
            ? roomyInset
            : tightInset;

        final uiStyle = GuildStyleTheme.of(context);
        final colors = Theme.of(context).colorScheme;
        final imageCoverSurface =
            uiStyle.style == AppUiStyle.relief && uiStyle.background.a == 0;
        final imageGlassSurface =
            uiStyle.style == AppUiStyle.glass && uiStyle.background.a == 0;
        final styledForeground = switch (uiStyle.style) {
          AppUiStyle.relief ||
          AppUiStyle.minimal ||
          AppUiStyle.retroLight ||
          AppUiStyle.retroDark ||
          AppUiStyle.fluorescent => colors.primary,
          AppUiStyle.monochrome => uiStyle.background,
          AppUiStyle.glass => uiStyle.foreground,
          _ => colors.onPrimary,
        };
        final button = FilledButton.tonal(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalInset,
              vertical: 10,
            ),
            minimumSize: const Size(0, 40),
            backgroundColor:
                uiStyle.isClassic ? null : Colors.transparent,
            foregroundColor:
                uiStyle.isClassic ? null : styledForeground,
            elevation: uiStyle.isClassic ? null : 0,
            shadowColor:
                uiStyle.isClassic ? null : Colors.transparent,
            surfaceTintColor:
                uiStyle.isClassic ? null : Colors.transparent,
            side: uiStyle.isClassic ? null : BorderSide.none,
            shape: uiStyle.isClassic
                ? null
                : RoundedRectangleBorder(
                    borderRadius: uiStyle.buttonBorderRadius,
                  ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showIcon) ...[
                Icon(icon, size: iconSize),
                SizedBox(width: iconGap),
              ],
              Text(label, maxLines: 1, softWrap: false),
            ],
          ),
        );

        if (uiStyle.isClassic) return button;

        return GuildStyledSurface(
          role: GuildSurfaceRole.emphasized,
          borderRadius: uiStyle.buttonBorderRadius,
          backdropAvailable: uiStyle.isGlass,
          // Image glass uses the font colour as its primary. An opaque
          // primary fill would hide the icon and label drawn in that same
          // colour; keep the raised control translucent instead.
          backgroundColor: imageCoverSurface
              ? Colors.transparent
              : imageGlassSurface
                  ? colors.primary.withValues(alpha: 0.14)
                  : colors.primary,
          child: button,
        );
      },
    );
  }
}

class SummarySyncConflictDot extends StatelessWidget {
  const SummarySyncConflictDot({super.key});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: '有同步冲突待确认',
      child: Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.tertiary,
        shape: BoxShape.circle,
      ),
      ),
    );
  }
}
