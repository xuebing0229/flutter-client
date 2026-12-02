import 'dart:convert';

import 'package:flutter/material.dart';
import '../../../core/user_error_message.dart';

import '../../../core/account/account_models.dart';
import '../../../core/sync/sync_models.dart';
import '../../../core/sync/sync_workspace_engine.dart';
import '../../focus/state/focus_store.dart';
import '../../orders/data/node_presets.dart';
import '../../orders/state/order_store.dart';
import '../../products/state/product_store.dart';
import 'sync_page_common.dart';

class SyncConflictContext {
  const SyncConflictContext({
    required this.accountState,
    required this.deviceId,
    required this.nodePresetStore,
    required this.orderStore,
    required this.productStore,
    required this.focusStore,
  });

  final AccountSyncState? accountState;
  final String deviceId;
  final NodePresetStore nodePresetStore;
  final OrderStore orderStore;
  final ProductStore productStore;
  final FocusStore focusStore;
}

/// Original native conflict display and choice UI, independent of transport.
class SyncConflictSection extends StatelessWidget {
  const SyncConflictSection({
    required this.coordinator,
    required this.conflicts,
    required this.onResolve,
    super.key,
  });
  final SyncConflictContext coordinator;
  final List<SyncConflictView> conflicts;
  final Future<void> Function(SyncConflictView, int) onResolve;

  @override
  Widget build(BuildContext context) {
    return SyncSectionCard(
                  title: '同步冲突（${conflicts.length}）',
                  icon: Icons.rule_folder_outlined,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '请选择最终要保留的版本。每个选项都会标明来自哪台设备，并用容易看懂的方式说明差异。',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (final conflict in conflicts)
                        _ConflictTile(
                          view: conflict,
                          coordinator: coordinator,
                          onChoose: (index) async {
                            try {
                              await onResolve(
                                conflict,
                                index,
                              );
                            } catch (error) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(userErrorMessage(error, action: '处理冲突失败'))));
                              }
                            }
                          },
                        ),
                    ],
                  ),
                );
  }
}

class _ConflictTile extends StatelessWidget {
  const _ConflictTile({
    required this.view,
    required this.coordinator,
    required this.onChoose,
  });

  final SyncConflictView view;
  final SyncConflictContext coordinator;
  final ValueChanged<int> onChoose;

  @override
  Widget build(BuildContext context) {
    final candidates = view.conflict.candidates;
    final colors = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _conflictSubject(coordinator, view),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                '这项内容在两台设备上不一样，点选你最终想保留的版本。',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 10),
              for (var index = 0; index < candidates.length; index++) ...[
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => onChoose(index),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _deviceLabel(
                              coordinator,
                              candidates[index].deviceId,
                            ),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _formatConflictValue(
                              view.conflict.field,
                              candidates[index].value,
                            ),
                            style: TextStyle(color: colors.onSurface),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (index != candidates.length - 1)
                  const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

String _shortDeviceId(String value) {
  if (value.isEmpty) return '未知设备';
  if (value.length <= 12) return value;
  return '${value.substring(0, 7)}…${value.substring(value.length - 4)}';
}

String _deviceLabel(SyncConflictContext coordinator, String deviceId) {
  final device = coordinator.accountState?.devices[deviceId];
  if (device == null) {
    return '未知设备（${_shortDeviceId(deviceId)}）';
  }

  final platform = switch (device.platform.toLowerCase()) {
    'windows' => '电脑',
    'android' || 'ios' => '手机',
    'macos' || 'linux' => '电脑',
    _ => device.platform,
  };
  final local = deviceId == coordinator.deviceId ? ' · 本机' : '';
  return '${device.name} · $platform$local';
}

String _conflictSubject(
  SyncConflictContext coordinator,
  SyncConflictView view,
) {
  switch (view.kind) {
    case SyncEntityKind.settings:
      return '界面设置 · ${view.fieldLabel}';
    case SyncEntityKind.nodePreset:
      for (final preset in coordinator.nodePresetStore.presets) {
        if (preset.id == view.recordId) {
          return '节点预设「${preset.name}」 · ${view.fieldLabel}';
        }
      }
      return '节点预设 · ${view.fieldLabel}';
    case SyncEntityKind.order:
      for (final order in coordinator.orderStore.orders) {
        if (order.id == view.recordId) {
          return '排单「${order.title}」 · ${view.fieldLabel}';
        }
      }
      return '排单 · ${view.fieldLabel}';
    case SyncEntityKind.product:
      for (final product in coordinator.productStore.products) {
        if (product.id == view.recordId) {
          return '成品「${product.title}」 · ${view.fieldLabel}';
        }
      }
      return '成品 · ${view.fieldLabel}';
    case SyncEntityKind.focusSession:
      for (final session in coordinator.focusStore.sessions) {
        if (session.id == view.recordId) {
          final label = session.orderTitleSnapshot?.trim();
          return '专注「${label == null || label.isEmpty ? '自由专注' : label}」 · ${view.fieldLabel}';
        }
      }
      return '专注记录 · ${view.fieldLabel}';
  }
}

String _formatConflictValue(String field, Object? value) {
  if (value == null) return '未设置';

  if (value is bool) {
    return switch (field) {
      'orderCardView' || 'productCardView' =>
        value ? '使用卡片视图' : '使用列表视图',
      'desktopNavigationOpen' => value ? '导航栏展开' : '导航栏收起',
      'isPinned' => value ? '已置顶' : '未置顶',
      'isArchived' => value ? '已归档' : '未归档',
      SyncRecord.deletedField => value ? '删除这条数据' : '保留这条数据',
      _ => value ? '开启' : '关闭',
    };
  }

  if (field == 'imageTheme' && value is Map) {
    final asset = value['asset'];
    final name = asset is Map ? asset['name'] : null;
    final mode = value['imageBackgroundMode'] == 'cover' ? '全图覆盖' : '玻璃透明';
    return value['appearanceMode'] == 'image'
        ? '${name ?? '背景图'} · $mode'
        : '彩色主题${name == null ? '' : '（保留背景图：$name）'}';
  }

  if (field == 'themeMode' && value is String) {
    return switch (value) {
      'light' => '浅色模式',
      'dark' => '深色模式',
      'system' => '跟随系统',
      _ => value,
    };
  }

  if ((field == 'orderSortMode' || field == 'productSortMode') &&
      value is String) {
    return switch (value) {
      'defaultOrder' => '默认排序',
      'income' => '按收入金额',
      'deadline' => '按截稿时间',
      'soldCount' => '按售出数量',
      _ => value,
    };
  }

  if (field == 'nodes' && value is List) {
    return _formatNodeList(value);
  }

  if (field == 'nodePresetSnapshot' && value is Map) {
    final name = value['name']?.toString().trim();
    final nodes = value['nodes'];
    final nodeText = nodes is List ? _formatNodeList(nodes) : '节点内容已修改';
    return name == null || name.isEmpty ? nodeText : '$name：$nodeText';
  }

  if (field == 'tags' && value is List) {
    return value.isEmpty ? '无标签' : value.join('、');
  }
  if (field == 'referenceImages' && value is List) {
    return '${value.length} 张参考图';
  }
  if (field == 'saleRecords' && value is List) {
    return '${value.length} 条售出记录';
  }

  if (value is String) {
    if (value.isEmpty) return '空';
    if (<String>{
      'deadline',
      'completedAt',
      'settledAt',
      'archivedAt',
    }.contains(field)) {
      final parsed = DateTime.tryParse(value);
      if (parsed != null) {
        final local = parsed.toLocal();
        String two(int number) => number.toString().padLeft(2, '0');
        return '${local.year}-${two(local.month)}-${two(local.day)} '
            '${two(local.hour)}:${two(local.minute)}';
      }
    }
    return value;
  }

  if (value is num) {
    return switch (field) {
      'price' ||
      'supplementAmount' ||
      'deductionAmount' ||
      'settledIncome' ||
      'customRefundAmount' => '¥$value',
      'onlinePercent' || 'currentNodeProgress' => '$value%',
      _ => value.toString(),
    };
  }

  if (value is List) return '${value.length} 项内容';
  if (value is Map) return '一组设置（${value.length} 项）';

  final text = jsonEncode(value);
  return text.length <= 120 ? text : '${text.substring(0, 117)}…';
}

String _formatNodeList(List<dynamic> nodes) {
  final parts = <String>[];
  for (final item in nodes) {
    if (item is! Map) continue;
    final name = item['name']?.toString().trim();
    final progress = item['progressPercent'];
    if (name == null || name.isEmpty) continue;
    parts.add(progress is num ? '$name ${progress.toInt()}%' : name);
  }
  return parts.isEmpty ? '节点列表为空' : parts.join(' → ');
}

