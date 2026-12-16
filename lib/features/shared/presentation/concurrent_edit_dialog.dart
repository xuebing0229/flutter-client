import 'package:flutter/material.dart';
import '../../../core/theme/guild_layered_material.dart';

enum ConcurrentEditChoice { cancel, useSynced, keepLocal }

Future<ConcurrentEditChoice> showConcurrentEditDialog({
  required BuildContext context,
  required String subject,
  required List<String> fields,
}) async {
  final choice = await showDialog<ConcurrentEditChoice>(
    context: context,
    builder: (dialogContext) => GuildAlertDialog(
      scrollable: true,
      title: Text('$subject已在另一处更新'),
      content: Text(
        '你编辑期间，同步设备也修改了${fields.join('、')}。'
        '未冲突的字段会自动合并；这些同字段修改需要你选择保留哪一边。',
      ),
      actions: [
        TextButton(
          onPressed: () =>
              Navigator.of(dialogContext).pop(ConcurrentEditChoice.cancel),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () =>
              Navigator.of(dialogContext).pop(ConcurrentEditChoice.useSynced),
          child: const Text('使用同步版本'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(dialogContext).pop(ConcurrentEditChoice.keepLocal),
          child: const Text('保留本机修改'),
        ),
      ],
    ),
  );

  return choice ?? ConcurrentEditChoice.cancel;
}

/// Re-read after each dialog. Commit synchronously with the last read so
/// another device's edit cannot slip between conflict checking and saving.
Future<void> saveAfterConflictReview<T extends Object>({
  required BuildContext context,
  required String subject,
  required T? Function() readCurrent,
  required List<String> Function(T) concurrentFields,
  required void Function(T current, Set<String> useSynced) save,
}) async {
  // A choice to keep the local edit only authorizes overwriting the
  // snapshot that was reviewed. A synced choice always keeps the latest value.
  final keepLocal = <String, T>{};
  final useSynced = <String>{};
  while (true) {
    if (!context.mounted) return;
    final current = readCurrent();
    if (current == null) return;
    final conflicts = concurrentFields(current);
    // Archiving/restoring is a separate settlement operation, not a draft
    // field. Neither choice in the field merge dialog can change it safely.
    if (conflicts.contains('归档状态')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('归档状态已同步变更，请取消本次编辑后重新编辑。')),
      );
      return;
    }
    final fields = conflicts.where((field) =>
        !useSynced.contains(field) &&
        !identical(keepLocal[field], current)).toList(growable: false);
    if (fields.isEmpty) {
      save(current, useSynced);
      return;
    }
    final choice = await showConcurrentEditDialog(
      context: context,
      subject: subject,
      fields: fields,
    );
    if (choice == ConcurrentEditChoice.cancel) return;
    if (choice == ConcurrentEditChoice.useSynced) {
      useSynced.addAll(fields);
    } else {
      for (final field in fields) {
        keepLocal[field] = current;
      }
    }
  }
}
