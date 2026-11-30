import 'package:flutter/material.dart';

import '../../../core/theme/guild_visual_theme.dart';

class WorkspaceStatsCard extends StatelessWidget {
  const WorkspaceStatsCard({
    required this.child,
    super.key,
  });

  final Widget child;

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
          padding: const EdgeInsets.all(18),
          child: child,
        ),
      ),
    );
  }
}

