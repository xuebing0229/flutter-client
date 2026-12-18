import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../../core/theme/guild_layered_material.dart';

import '../../../core/changelog/adventurer_news.dart';

/// Shared installation-level update prompt, including acknowledgement.
Future<void> showPendingAdventurerNews(
  BuildContext context,
  AdventurerNewsStore store,
) async {
  try {
    final notice = await store.pending();
    if (!context.mounted || notice == null) return;
    final acknowledged = await showAdventurerNewsDialog(context, notice: notice);
    if (acknowledged) await store.acknowledge(notice.currentBuild);
  } catch (_) {
    // A changelog popup must never break or overwrite work data.
  }
}

Future<void> showAdventurerNewsHistory(BuildContext context) async {
  final build = await const AdventurerNewsStore().installedBuild();
  if (!context.mounted) return;
  await showAdventurerNewsDialog(
    context,
    history: true,
    notice: AdventurerNewsNotice(
      previousBuild: 0,
      currentBuild: build,
      entries: newsBetweenCurrentChannelBuilds(0, build),
    ),
  );
}

/// Returns true only if the user deliberately dismisses the notice.
Future<bool> showAdventurerNewsDialog(
  BuildContext context, {
  required AdventurerNewsNotice notice,
  bool history = false,
}) async {
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          final theme = Theme.of(dialogContext);
          final colors = theme.colorScheme;
          final size = MediaQuery.sizeOf(dialogContext);
          final showVersionGroups = history || notice.entries.any(
            (entry) => entry.introducedBuild != notice.currentBuild,
          );
          return GuildAlertDialog(
            title: Row(
              children: [
                Icon(Icons.auto_stories_rounded, color: colors.primary),
                const SizedBox(width: 10),
                const Flexible(
                  child: Text('冒险者新见闻', style: TextStyle(
                    fontWeight: FontWeight.w800,
                  )),
                ),
              ],
            ),
            content: SizedBox(
              width: math.max(0.0, math.min(540.0, size.width - 100)),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: size.height * 0.62),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        history
                            ? '公会历次更新记录'
                            : '${adventurerNewsVersionLabel(notice.previousBuild)} → ${adventurerNewsVersionLabel(notice.currentBuild)} · 本次更新内容',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (notice.entries.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            '本次版本暂无单独登记的新功能。',
                            style: theme.textTheme.bodyLarge,
                          ),
                        )
                      else
                        for (var i = 0; i < notice.entries.length; i++) ...[
                          if (showVersionGroups &&
                              (i == 0 ||
                                  notice.entries[i - 1].displayVersion !=
                                      notice.entries[i].displayVersion))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Text(
                                'v${notice.entries[i].displayVersion}',
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          _NewsEntry(entry: notice.entries[i]),
                        ],
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(history ? '返回公会' : '我知道啦'),
              ),
            ],
          );
        },
      ) ??
      false;
}

/// One continuous reading surface; the catalog remains versioned but the
/// interface must not display each entry inside another separate card.
class _NewsEntry extends StatelessWidget {
  const _NewsEntry({required this.entry});

  final AdventurerNewsEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            entry.title,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          Text(entry.description, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }
}
