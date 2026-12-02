import 'package:flutter/material.dart';

import 'layout_spacing.dart';

/// Reuses the original preset-list chrome without merging editor behavior.
class PresetListPage<T> extends StatelessWidget {
  const PresetListPage({
    required this.title, required this.createLabel, required this.store,
    required this.presets, required this.name, required this.subtitle,
    required this.onOpen, this.emptyMessage, super.key,
  });

  final String title;
  final String createLabel;
  final Listenable store;
  final List<T> Function() presets;
  final String Function(T) name;
  final Widget Function(T) subtitle;
  final void Function(BuildContext, T?) onOpen;
  final String? emptyMessage;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    ),
    body: AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final items = presets();
        if (items.isEmpty && emptyMessage != null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                emptyMessage!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          );
        }
        return ListView.separated(
          padding: AppLayoutSpacing.pageScrollPaddingWithAction(
            context, left: 16, top: 16, right: 16,
          ),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final preset = items[index];
            return Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                title: Text(name(preset), style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: subtitle(preset),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => onOpen(context, preset),
              ),
            );
          },
        );
      },
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => onOpen(context, null),
      icon: const Icon(Icons.add_rounded),
      label: Text(createLabel),
    ),
  );
}
