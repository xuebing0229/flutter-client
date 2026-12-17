import 'package:flutter/foundation.dart' show mergeSort;
import 'package:flutter/material.dart';
import '../../../core/theme/guild_layered_material.dart';

import '../../../core/theme/app_ui_style.dart';
import '../../../core/theme/guild_visual_theme.dart';
import 'help_tooltip.dart';
import 'layout_spacing.dart';

/// Input follows the store's default order. Keep that order for equal keys.
List<T> pinnedFirst<T>(
  Iterable<T> items, {
  required bool Function(T) isPinned,
  Comparator<T>? compare,
}) {
  final pinned = <T>[];
  final regular = <T>[];
  for (final item in items) {
    (isPinned(item) ? pinned : regular).add(item);
  }
  if (compare != null) {
    mergeSort(pinned, compare: compare);
    mergeSort(regular, compare: compare);
  }
  return pinned..addAll(regular);
}

class CollectionBulkItem {
  const CollectionBulkItem({
    required this.id,
    required this.title,
    this.subtitle,
  });

  final String id;
  final String title;
  final String? subtitle;
}

class SearchFilterOption {
  const SearchFilterOption({
    required this.id,
    required this.label,
  });

  final String id;
  final String label;
}

class CollectionSearchField extends StatefulWidget {
  const CollectionSearchField({
    required this.controller,
    required this.query,
    required this.hintText,
    required this.onChanged,
    required this.onClear,
    this.filters = const [],
    this.selectedFilter,
    this.onFilterChanged,
    super.key,
  });

  final TextEditingController controller;
  final String query;
  final String hintText;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final List<SearchFilterOption> filters;
  final String? selectedFilter;
  final ValueChanged<String>? onFilterChanged;

  @override
  State<CollectionSearchField> createState() => _CollectionSearchFieldState();
}

class _CollectionSearchFieldState extends State<CollectionSearchField> {
  final FocusNode _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  Widget? _buildSuffix() {
    final hasClear = widget.query.isNotEmpty;
    final hasFilters = widget.filters.isNotEmpty;
    if (!hasClear && !hasFilters) return null;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasClear)
          IconButton(
            tooltip: '清空',
            onPressed: widget.onClear,
            icon: const Icon(Icons.close_rounded),
          ),
        if (hasFilters)
          guildPopupMenuButton<String>(
            tooltip: '选择搜索范围',
            initialValue: widget.selectedFilter,
            onSelected: (value) => widget.onFilterChanged?.call(value),
            itemBuilder: (context) => [
              for (final option in widget.filters)
                PopupMenuItem<String>(
                  value: option.id,
                  child: Row(
                    children: [
                      SizedBox(
                        width: 28,
                        child: widget.selectedFilter == option.id
                            ? const Icon(Icons.check_rounded, size: 19)
                            : null,
                      ),
                      Text(option.label),
                    ],
                  ),
                ),
            ],
            icon: const Icon(Icons.expand_more_rounded),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Builder(
        builder: (context) {
          final style = GuildStyleTheme.of(context);
          final colors = Theme.of(context).colorScheme;
          final suffix = _buildSuffix();

          InputDecoration decoration({
            required BorderRadius radius,
            required bool minimal,
          }) {
            if (minimal) {
              return InputDecoration(
                hintText: widget.hintText,
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: suffix,
                filled: false,
                border: UnderlineInputBorder(
                  borderSide: BorderSide(
                    color: style.borderColor,
                    width: 1,
                  ),
                ),
                enabledBorder: UnderlineInputBorder(
                  borderSide: BorderSide(
                    color: style.borderColor,
                    width: 1,
                  ),
                ),
                focusedBorder: UnderlineInputBorder(
                  borderSide: BorderSide(
                    color: colors.primary,
                    width: 1.4,
                  ),
                ),
              );
            }

            if (!style.isClassic) {
              // Non-classic search fields are a single styled surface.
              // Do not paint a second TextField box inside the outer shell.
              return InputDecoration(
                hintText: widget.hintText,
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: suffix,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              );
            }

            return InputDecoration(
              hintText: widget.hintText,
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: suffix,
              filled: true,
              fillColor: colors.surfaceContainerLow,
              border: OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide.none,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(
                  color: colors.outlineVariant.withValues(alpha: 0.48),
                  width: 0.7,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(
                  color: colors.primary,
                  width: 1.2,
                ),
              ),
            );
          }

          final minimal = style.style == AppUiStyle.minimal;
          final imageCoverSurface =
              style.style == AppUiStyle.relief && style.background.a == 0;
          final radius = style.isClassic
              ? BorderRadius.circular(18)
              : style.inputBorderRadius;
          final inputSurface = switch (style.style) {
            AppUiStyle.classic => colors.surfaceContainerLow,
            AppUiStyle.relief => style.background,
            AppUiStyle.minimal => style.background,
            AppUiStyle.bold => style.surface,
            AppUiStyle.geometric => style.surface,
            AppUiStyle.retroLight => Colors.white,
            AppUiStyle.retroDark => Colors.black.withValues(alpha: 0.40),
            AppUiStyle.fluorescent =>
              Theme.of(context).brightness == Brightness.dark
                  ? Color.alphaBlend(
                      colors.primary.withValues(alpha: 0.03),
                      style.surface,
                    )
                  : style.surface,
            AppUiStyle.collage => style.surface,
            AppUiStyle.monochrome => style.surfaceAlt,
            AppUiStyle.clay => style.background,
            AppUiStyle.glass => style.surface,
          };
          final field = TextField(
            controller: widget.controller,
            focusNode: _focusNode,
            onChanged: widget.onChanged,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _focusNode.unfocus(),
            decoration: decoration(radius: radius, minimal: minimal),
          );

          if (minimal) return field;

          return GuildStyledSurface(
            // Full-cover image theme is a raised image-clad control, not a
            // recessed transparent field. Glass mode keeps the inset glass.
            role: imageCoverSurface
                ? GuildSurfaceRole.chrome
                : GuildSurfaceRole.inset,
            borderRadius: radius,
            backdropAvailable: style.isGlass,
            backgroundColor:
                imageCoverSurface ? Colors.transparent : inputSurface,
            child: field,
          );
        },
      ),
    );
  }
}

class CollectionToolbar extends StatelessWidget {
  const CollectionToolbar({
    required this.title,
    required this.count,
    this.sortControl,
    this.cardView = false,
    this.onToggleView,
    this.viewControl,
    this.helpMessage,
    this.summaryText,
    super.key,
  });

  final String title;
  final int count;
  final Widget? sortControl;
  final bool cardView;
  final VoidCallback? onToggleView;
  final Widget? viewControl;
  final String? helpMessage;
  final String? summaryText;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Text(
                  '$title $count',
                  maxLines: 1,
                  softWrap: false,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                if (summaryText != null) ...[
                  const SizedBox(width: 10),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        summaryText!,
                        maxLines: 1,
                        softWrap: false,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              color:
                                  Theme.of(context).colorScheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  ),
                ],
                if (helpMessage != null) ...[
                  const SizedBox(width: 6),
                  InlineHelpTooltip(message: helpMessage!),
                ],
              ],
            ),
          ),
          const SizedBox(width: 6),
          if (sortControl != null) sortControl!,
          if (viewControl != null)
            viewControl!
          else if (onToggleView != null)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onToggleView,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      cardView
                          ? Icons.grid_view_rounded
                          : Icons.view_agenda_outlined,
                      size: 20,
                    ),
                    const SizedBox(width: 6),
                    Text(cardView ? '卡片视图' : '列表视图'),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Future<void> showCollectionQuickActions({
  required BuildContext context,
  required String title,
  required bool isPinned,
  required VoidCallback onTogglePinned,
  VoidCallback? onArchive,
  VoidCallback? onBulkArchive,
  required VoidCallback onDelete,
  VoidCallback? onBulkDelete,
}) {
  FocusManager.instance.primaryFocus?.unfocus();

  return showGuildModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      final media = MediaQuery.of(sheetContext);
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: media.size.height * 0.78,
          ),
          child: SingleChildScrollView(
            padding: AppLayoutSpacing.bottomSheetContentPadding,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                      ),
                ListTile(
                  leading: Icon(
                    isPinned
                        ? Icons.push_pin_outlined
                        : Icons.push_pin_rounded,
                  ),
                  title: Text(isPinned ? '取消置顶' : '置顶'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    onTogglePinned();
                  },
                ),
                if (onArchive != null)
                  ListTile(
                    leading: const Icon(Icons.archive_outlined),
                    title: const Text('归档'),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onArchive();
                    },
                  ),
                ListTile(
                  leading: const Icon(
                    Icons.delete_outline_rounded,
                    color: Colors.red,
                  ),
                  title: const Text(
                    '删除',
                    style: TextStyle(color: Colors.red),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    onDelete();
                  },
                ),
                if (onBulkArchive != null || onBulkDelete != null)
                  const Divider(height: 12),
                if (onBulkArchive != null)
                  ListTile(
                    leading: const Icon(Icons.library_add_check_outlined),
                    title: const Text('批量归档'),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onBulkArchive();
                    },
                  ),
                if (onBulkDelete != null)
                  ListTile(
                    leading: const Icon(
                      Icons.delete_sweep_outlined,
                      color: Colors.red,
                    ),
                    title: const Text(
                      '批量删除',
                      style: TextStyle(color: Colors.red),
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      onBulkDelete();
                    },
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

Future<bool> confirmLocalDelete({
  required BuildContext context,
  required String noun,
  required String title,
}) async {
  FocusManager.instance.primaryFocus?.unfocus();
  return confirmDeleteDialog(
    context: context,
    title: '删除这个$noun？',
    message: '“$title”删除后将从本地数据中移除。',
  );
}

Future<bool> confirmDeleteDialog({
  required BuildContext context,
  required String title,
  required String message,
  String confirmLabel = '删除',
  bool destructive = false,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      return GuildAlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: destructive ? FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ) : null,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return confirmed == true;
}


Future<Set<String>?> showCollectionBulkPicker({
  required BuildContext context,
  required String title,
  required String confirmLabel,
  required List<CollectionBulkItem> items,
  Set<String> initialSelection = const <String>{},
  bool destructive = false,
}) {
  final selected = <String>{
    for (final id in initialSelection)
      if (items.any((item) => item.id == id)) id,
  };

  return showGuildModalBottomSheet<Set<String>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) {
      return StatefulBuilder(
        builder: (context, setSheetState) {
          final allSelected =
              items.isNotEmpty && selected.length == items.length;

          return SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(context).height * 0.72,
              child: Column(
                children: [
                  ListTile(
                    title: Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      '已选择 ${selected.length} 项',
                    ),
                    trailing: TextButton(
                      onPressed: items.isEmpty
                          ? null
                          : () {
                              setSheetState(() {
                                if (allSelected) {
                                  selected.clear();
                                } else {
                                  selected
                                    ..clear()
                                    ..addAll(items.map((item) => item.id));
                                }
                              });
                            },
                      child: Text(allSelected ? '取消全选' : '全选'),
                    ),
                  ),
                  if (destructive)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Text('删除后无法恢复，并同步至其他设备。',
                        style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final item = items[index];
                        final checked = selected.contains(item.id);
                        return CheckboxListTile(
                          value: checked,
                          title: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: item.subtitle == null
                              ? null
                              : Text(
                                  item.subtitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                          onChanged: (_) {
                            setSheetState(() {
                              if (checked) {
                                selected.remove(item.id);
                              } else {
                                selected.add(item.id);
                              }
                            });
                          },
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: AppLayoutSpacing.bulkSheetFooterPadding,
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: destructive
                            ? FilledButton.styleFrom(
                                backgroundColor:
                                    Theme.of(context).colorScheme.error,
                                foregroundColor:
                                    Theme.of(context).colorScheme.onError,
                              )
                            : null,
                        onPressed: selected.isEmpty
                            ? null
                            : () => Navigator.of(sheetContext).pop(
                                  Set<String>.from(selected),
                                ),
                        icon: Icon(
                          destructive
                              ? Icons.delete_sweep_outlined
                              : Icons.done_all_rounded,
                        ),
                        label: Text(
                          '$confirmLabel（${selected.length}）',
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// Original collection sort and view selectors, shared by orders and products.
Widget collectionSortMenu<T>({
  required T selected,
  required Iterable<T> modes,
  required String Function(T) label,
  required ValueChanged<T> onSelected,
}) => guildPopupMenuButton<T>(
  tooltip: '选择排序方式',
  initialValue: selected,
  onSelected: onSelected,
  itemBuilder: (context) => [
    for (final mode in modes)
      PopupMenuItem<T>(
        value: mode,
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: selected == mode
                  ? const Icon(Icons.check_rounded, size: 19)
                  : null,
            ),
            Expanded(child: Text(label(mode))),
          ],
        ),
      ),
  ],
  icon: const Icon(Icons.sort_rounded),
);

Widget collectionViewMenu({
  required bool useOverviewView,
  required bool useCardView,
  required ValueChanged<bool> onCardViewChanged,
  ValueChanged<bool>? onOverviewViewChanged,
}) => guildPopupMenuButton<String>(
                        tooltip: '切换视图',
                        initialValue: useOverviewView
                            ? 'overview'
                            : useCardView
                                ? 'card'
                                : 'list',
                        onSelected: (value) {
                          if (value == 'overview') {
                            onCardViewChanged(false);
                            onOverviewViewChanged?.call(true);
                          } else if (value == 'card') {
                            onOverviewViewChanged?.call(false);
                            onCardViewChanged(true);
                          } else {
                            onOverviewViewChanged?.call(false);
                            onCardViewChanged(false);
                          }
                        },
                        itemBuilder: (context) => const [
                          PopupMenuItem(
                            value: 'list',
                            child: Text('列表视图'),
                          ),
                          PopupMenuItem(
                            value: 'card',
                            child: Text('卡片视图'),
                          ),
                          PopupMenuItem(
                            value: 'overview',
                            child: Text('总概览视图'),
                          ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                useOverviewView
                                    ? Icons.view_compact_alt_rounded
                                    : useCardView
                                        ? Icons.grid_view_rounded
                                        : Icons.view_agenda_outlined,
                                size: 20,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                useOverviewView
                                    ? '总概览'
                                    : useCardView
                                        ? '卡片视图'
                                        : '列表视图',
                              ),
                              const SizedBox(width: 2),
                              const Icon(
                                Icons.arrow_drop_down_rounded,
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                      );

class CollectionOverviewColumnsField extends StatelessWidget {
  const CollectionOverviewColumnsField({
    required this.controller,
    required this.focusNode,
    this.onChanged,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Row(
      children: [
        const Text('每行'),
        const SizedBox(width: 8),
        SizedBox(
          width: 44,
          child: TextFormField(
            controller: controller,
            focusNode: focusNode,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            decoration: const InputDecoration(isDense: true),
            onChanged: (raw) {
              final parsed = int.tryParse(raw.trim());
              if (parsed == null) return;
              onChanged?.call(parsed < 1 ? 1 : parsed);
            },
          ),
        ),
        const SizedBox(width: 5),
        const Text('列'),
      ],
    ),
  );
}

void syncOverviewColumnsController({
  required TextEditingController controller,
  required int previousColumns,
  required int columns,
}) {
  if (previousColumns == columns) return;

  final current = int.tryParse(controller.text.trim());
  if (current == columns) return;

  final text = columns.toString();
  controller.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );
}

Future<String?> showNameInputDialog({
  required BuildContext context,
  required String title,
  required InputDecoration decoration,
  String initialValue = '',
  int? maxLength,
  String confirmLabel = '保存',
  bool submitOnDone = false,
  bool requireNonEmpty = false,
}) {
  var input = initialValue;
  return showDialog<String>(
    context: context,
    builder: (dialogContext) {
      void submit(String value) {
        if (requireNonEmpty && value.trim().isEmpty) return;
        Navigator.of(dialogContext).pop(requireNonEmpty ? value.trim() : value);
      }

      return GuildAlertDialog(
        scrollable: true,
        title: Text(title),
        content: TextFormField(
          initialValue: initialValue,
          onChanged: (value) => input = value,
          autofocus: true,
          maxLength: maxLength,
          decoration: decoration,
          textInputAction: submitOnDone ? TextInputAction.done : null,
          onFieldSubmitted: submitOnDone ? submit : null,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => submit(input),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
}
