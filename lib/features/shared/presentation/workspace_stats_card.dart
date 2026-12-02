import 'package:flutter/material.dart';

import '../../../core/theme/guild_visual_theme.dart';

class WorkspaceStatsCard extends StatelessWidget {
  const WorkspaceStatsCard({
    required this.child,
    this.padding = const EdgeInsets.all(18),
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final style = GuildStyleTheme.of(context);
    final radius =
        style.isClassic ? BorderRadius.circular(18) : style.cardBorderRadius;
    return GuildStyledSurface(
      role: GuildSurfaceRole.content,
      borderRadius: radius,
      backdropAvailable: style.isGlass,
      child: Material(
        color: style.isClassic
            ? Theme.of(context).colorScheme.surface
            : Colors.transparent,
        borderRadius: radius,
        child: Padding(
          padding: padding,
          child: child,
        ),
      ),
    );
  }
}



class WorkspaceInfoCard extends StatelessWidget {
  const WorkspaceInfoCard({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final style = GuildStyleTheme.of(context);
    final radius =
        style.isClassic ? BorderRadius.circular(16) : style.surfaceBorderRadius;
    return GuildStyledSurface(
      role: GuildSurfaceRole.inset,
      borderRadius: radius,
      backdropAvailable: style.isGlass,
      child: Material(
        color: style.isClassic
            ? Theme.of(context).colorScheme.surfaceContainerLow
            : Colors.transparent,
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: child,
        ),
      ),
    );
  }
}
