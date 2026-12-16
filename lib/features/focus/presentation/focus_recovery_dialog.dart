import 'package:flutter/material.dart';
import '../../../core/theme/guild_layered_material.dart';

import '../state/focus_store.dart';

/// Original native recovery dialog, shared by every workspace.
Future<void> showFocusRecoveryDialog(
  BuildContext context, {
  required FocusStore focusStore,
  required String sessionId,
  required DateTime cutoff,
}) async {
    final active = focusStore.activeSession;
    if (active == null || active.id != sessionId) return;

    String two(int value) => value.toString().padLeft(2, '0');
    final local = cutoff.toLocal();
    final cutoffText =
        '${local.year}/${two(local.month)}/${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';

    final action = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => GuildAlertDialog(
        title: const Text('发现未结束的专注'),
        content: Text(
          '上次离开公会时，这次专注还在计时。'
          '你可以继续计时、按上次离开时间（$cutoffText）结束，或作废这次记录。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('discard'),
            child: const Text('作废本次'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('end'),
            child: const Text('按离开时间结束'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('continue'),
            child: const Text('继续计时'),
          ),
        ],
      ),
    );

    final current = focusStore.activeSession;
    if (current == null || current.id != sessionId) return;
    if (action == 'end') {
      focusStore.stopActiveAt(cutoff);
    } else if (action == 'discard') {
      focusStore.discardActive();
    }
  }
