import 'package:flutter/material.dart';

import 'guide_dialog_common.dart';

/// Shared session behavior: only persistence and workspace navigation vary
/// by platform.
class AbstractModeSession {
  AbstractModeSession(bool initialMode) : _lastMode = initialMode;

  bool _lastMode;
  bool _hidden = false;
  bool _guideVisible = false;

  bool update(bool mode) {
    final entered = !_lastMode && mode;
    if (_lastMode && !mode) _hidden = false;
    _lastMode = mode;
    return entered;
  }

  bool featureToggleVisible(bool abstractMode, bool abstractEffects) =>
      !abstractMode || !abstractEffects || !_hidden;

  bool hideFeatureToggle(bool abstractMode, bool abstractEffects) {
    if (!abstractMode || !abstractEffects) return false;
    _hidden = true;
    return true;
  }

  Future<void> showTutorial(
    BuildContext context, {
    required bool abstractMode,
    required Future<void> Function() showDetailedGuide,
  }) async {
    if (!context.mounted) return;
    if (abstractMode) {
      await showAbstractModeGuide(context);
    } else {
      await showDetailedGuide();
    }
  }

  Future<void> showOnce(
    BuildContext context, {
    required bool Function() isAbstractMode,
    required Future<bool> Function() hasSeen,
    required Future<void> Function() markSeen,
  }) async {
    if (_guideVisible || !context.mounted) return;
    _guideVisible = true;
    try {
      if (await hasSeen()) return;
      if (!context.mounted || !isAbstractMode()) return;
      await showAbstractModeGuide(context, forced: true);
      await markSeen();
    } finally {
      _guideVisible = false;
    }
  }
}


const _sections = <GuideSection>[
  sharedGuideSection1,
  sharedGuideSection2,
  sharedGuideSection3,
  sharedGuideSection4,
  sharedGuideSection5,
  sharedGuideSection6,
  GuideSection(
    icon: Icons.tune_outlined,
    title: '附加功能与截稿提醒',
    body: '“附加功能开关”用于按工作习惯收起不常用入口。',
    bullets: [
      '可以开启搜索、排序、成品、日程、统计和截稿通知提醒；基础字段始终保留。',
      '如您已丢失您的附加功能开关，可回到普通版寻找。',
      '截稿提醒默认在截止前 7 天和 1 天发出本地通知。首次开启时按引导打开通知、精确闹钟和后台运行权限。',
      '提醒异常时，去“设置 → 截稿提醒”查看状态并运行测试提醒。',
    ],
  ),
  sharedGuideSection8,
  GuideSection(
    icon: Icons.pause_circle_outline_rounded,
    title: '设备同步：日常控制与冲突',
    body: '“设备同步”页同时显示同步开关、连接状态和冲突处理。',
    bullets: [
      '开关打开时，前台和后台都会自动交换设备数据；手机可能显示持续同步通知，这是后台同步服务的运行状态。',
      '开关关闭时，前台和后台都暂停交换数据，本地编辑会保留；重新打开后再继续同步。',
      '“等待其他设备”表示本机同步核心已经就绪，正在等待已配对设备上线连接。',
      '出现数据冲突时，在同步页逐项选择要保留的设备版本，确认后才会继续合并。',
    ],
  ),
  sharedGuideSection10,
  sharedGuideSection11,
];

Future<void> showAbstractModeGuide(
  BuildContext context, {
  bool forced = false,
}) => showGuildGuideDialog(
  context,
  title: '画师工作台（抽象版）使用教程',
  subtitle: '从接稿、交付到双端同步，按需要查看对应模块。',
  sections: _sections,
  forced: forced,
  footer: (dialogContext) => Align(
    alignment: Alignment.centerRight,
    child: FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: Colors.red,
        foregroundColor: Colors.white,
      ),
      onPressed: () => Navigator.of(dialogContext).pop(),
      child: const Text('签订契约'),
    ),
  ),
);
