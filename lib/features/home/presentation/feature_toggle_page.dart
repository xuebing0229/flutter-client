import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../shared/presentation/workspace_stats_card.dart';

import '../../../core/features/app_feature_store.dart';
import '../../shared/presentation/layout_spacing.dart';
import '../../shared/presentation/spotlight_guide.dart';
import '../../../core/notifications/order_deadline_reminder_service.dart';
import 'reminder_background_guide.dart';

class FeatureTogglePage extends StatelessWidget {
  const FeatureTogglePage({
    required this.store,
    this.onHideFeatureToggle,
    this.guideTargets,
    super.key,
  });

  final AppFeatureStore store;
  final VoidCallback? onHideFeatureToggle;
  final QuickStartGuideTargets? guideTargets;

  Future<void> _setDeadlineReminders(BuildContext context, bool enabled) async {
    if (!enabled) {
      await store.setEnabled(AppFeature.deadlineReminders, false);
      return;
    }

    const reminderService = OrderDeadlineReminderService();
    try {
      final granted = await reminderService.ensurePermission();
      if (!granted) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('没有通知权限，截稿提醒保持关闭。'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      if (context.mounted) {
        await showReminderBackgroundGuide(
          context: context,
          reminderService: reminderService,
        );
      }
      await store.setEnabled(AppFeature.deadlineReminders, true);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('通知设置没有完成，截稿提醒保持关闭。'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: SpotlightTarget(
          targetKey: guideTargets?.featureToggleTitleKey,
          child: const Text(
            '附加功能开关',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ),
      body: AnimatedBuilder(
        animation: store,
        builder: (context, _) {
          return ListView(
            padding: AppLayoutSpacing.pageScrollPadding(
              context,
              left: 16,
              top: 8,
              right: 16,
            ),
            children: [
              WorkspaceInfoCard(
                child: Text(
                  '关闭功能不删除数据。',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              SpotlightTarget(
                targetKey: guideTargets?.featureToggleKey,
                child: _FeatureSection(
                title: '排单附加项',
                children: [
                  _FeatureSwitch(
                    store: store,
                    feature: AppFeature.orderDashboard,
                    icon: Icons.dashboard_outlined,
                    title: '排单概况',
                  ),
                  _FeatureSwitch(
                    store: store,
                    feature: AppFeature.clientInfo,
                    icon: Icons.person_outline_rounded,
                    title: '单主信息',
                  ),
                  _FeatureSwitch(
                    store: store,
                    feature: AppFeature.customTags,
                    icon: Icons.label_outline_rounded,
                    title: '自定义标签',
                  ),
                  _FeatureSwitch(
                    store: store,
                    feature: AppFeature.referenceImages,
                    icon: Icons.collections_outlined,
                    title: '参考图',
                  ),
                  _FeatureSwitch(
                    store: store,
                    feature: AppFeature.nodeProgress,
                    icon: Icons.stacked_line_chart_rounded,
                    title: '节点小进度',
                  ),
                  _FeatureSwitch(
                    store: store,
                    feature: AppFeature.search,
                    icon: Icons.search_rounded,
                    title: '搜索',
                  ),
                  _FeatureSwitch(
                    store: store,
                    feature: AppFeature.sorting,
                    icon: Icons.sort_rounded,
                    title: '排序',
                  ),
                  _FeatureSwitch(
                    store: store,
                    feature: AppFeature.viewSwitch,
                    icon: Icons.grid_view_rounded,
                    title: '视图切换',
                  ),
                  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                    _FeatureSwitch(
                      store: store,
                      feature: AppFeature.deadlineReminders,
                      icon: Icons.notifications_active_outlined,
                      title: '截稿通知提醒',
                      subtitle: '截稿前 7 天、1 天提醒。',
                      onChanged: (value) =>
                          _setDeadlineReminders(context, value),
                    ),
                ],
              ),
              ),
              const SizedBox(height: 14),
              _FeatureSection(
                title: '独立板块',
                children: [
                  _FeatureSwitch(
                    store: store,
                    feature: AppFeature.products,
                    icon: Icons.image_outlined,
                    title: '成品',
                  ),
                  _FeatureSwitch(
                    store: store,
                    feature: AppFeature.schedule,
                    icon: Icons.calendar_month_outlined,
                    title: '日程',
                  ),
                  _FeatureSwitch(
                    store: store,
                    feature: AppFeature.statistics,
                    icon: Icons.bar_chart_outlined,
                    title: '统计',
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _FeatureSection(
                title: '桌宠与专注',
                children: [
                  _FeatureSwitch(
                    store: store,
                    feature: AppFeature.desktopPet,
                    icon: Icons.pets_outlined,
                    title: '桌宠（电脑端）',
                    subtitle: !kIsWeb && defaultTargetPlatform == TargetPlatform.windows
                        ? null : '仅电脑显示，设置双端同步。',
                  ),
                  _FeatureSwitch(
                    store: store,
                    feature: AppFeature.focus,
                    icon: Icons.timer_outlined,
                    title: '专注计时',
                  ),
                ],
              ),
              if (store.abstractMode) ...[
                const SizedBox(height: 14),
                _FeatureSection(
                  title: '版本玩法',
                  children: [
                    _FeatureSwitch(
                      store: store,
                      feature: AppFeature.abstractEffects,
                      icon: Icons.auto_awesome_rounded,
                      title: '抽象版表现',
                      subtitle: '关闭后仅保留美化。',
                    ),
                    if (store.abstractEffects && onHideFeatureToggle != null)
                      SwitchListTile(
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 8),
                        secondary: const Icon(Icons.visibility_off_outlined),
                        title: const Text('附加功能开关'),
                        subtitle: const Text('关闭后，本入口会在当前抽象版里消失。'),
                        value: true,
                        onChanged: (value) {
                          if (value) return;
                          onHideFeatureToggle?.call();
                          Navigator.of(context).maybePop();
                        },
                      ),
                  ],
                ),
              ],

            ],
          );
        },
      ),
    );
  }
}

class _FeatureSection extends StatelessWidget {
  const _FeatureSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return WorkspaceStatsCard(
      padding: const EdgeInsets.fromLTRB(10, 14, 10, 8),
      child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  title,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(height: 6),
              ...children,
            ],
      ),
    );
  }
}

class _FeatureSwitch extends StatelessWidget {
  const _FeatureSwitch({
    required this.store,
    required this.feature,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onChanged,
  });

  final AppFeatureStore store;
  final AppFeature feature;
  final IconData icon;
  final String title;
  final String? subtitle;
  final Future<void> Function(bool value)? onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
      secondary: Icon(icon),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      value: store.enabled(feature),
      onChanged: (value) async {
        final custom = onChanged;
        if (custom != null) {
          await custom(value);
        } else {
          await store.setEnabled(feature, value);
        }
      },
    );
  }
}


