import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/settings/workspace_navigation_model.dart';

import '../../../core/theme/guild_edition.dart';
import '../../../core/theme/guild_visual_theme.dart';
import '../../shared/presentation/spotlight_guide.dart';
import 'app_drawer.dart';

enum GuildAddMethod { manual, screenshot }

Future<GuildAddMethod?> showGuildAddMethodPicker(BuildContext context) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<GuildAddMethod>(
    context: context,
    showDragHandle: true,
    builder: (dialogContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_note_rounded),
              title: const Text('手动导入'),
              subtitle: const Text('逐项填写订单信息'),
              onTap: () => Navigator.pop(dialogContext, GuildAddMethod.manual),
            ),
            ListTile(
              leading: const Icon(Icons.document_scanner_outlined),
              title: const Text('截图导入'),
              subtitle: const Text('从平台截图识别多条，检查后批量添加'),
              onTap: () =>
                  Navigator.pop(dialogContext, GuildAddMethod.screenshot),
            ),
          ],
        ),
      ),
    ),
  );
}

class GuildWorkspaceTab {
  const GuildWorkspaceTab({
    required this.id,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.page,
  });

  final String id;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget page;
}

/// Shared application chrome used by Android, Windows and Web.
///
/// Platform-specific code owns storage, sync and account capabilities. The
/// visible navigation shell stays here so a UI/menu change is made once.
class GuildWorkspaceShell extends StatelessWidget {
  const GuildWorkspaceShell({
    required this.tabs,
    required this.selectedIndex,
    required this.onTabSelected,
    required this.title,
    required this.ready,
    required this.contentAvailable,
    required this.mobileBody,
    required this.desktopBody,
    required this.drawer,
    required this.desktopToolMenu,
    required this.desktopNavigationOpen,
    required this.onDesktopNavigationChanged,
    required this.toolSelected,
    this.unavailableBody,
    this.floatingActionButton,
    this.showAppBar = true,
    this.guideTargets,
    super.key,
  });

  final List<GuildWorkspaceTab> tabs;
  final int selectedIndex;
  final ValueChanged<int> onTabSelected;
  final String title;
  final bool ready;
  final bool contentAvailable;
  final Widget mobileBody;
  final Widget desktopBody;
  final Widget drawer;
  final Widget desktopToolMenu;
  final bool desktopNavigationOpen;
  final ValueChanged<bool> onDesktopNavigationChanged;
  final bool toolSelected;
  final Widget? unavailableBody;
  final Widget? floatingActionButton;
  final bool showAppBar;
  final QuickStartGuideTargets? guideTargets;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final useDesktopLayout = width >= 900;
    final uiStyle = GuildStyleTheme.of(context);
    final scope = GuildEditionScope.maybeOf(context);
    final edition = scope?.edition;
    final imageThemeActive = uiStyle.background.a == 0;

    return Scaffold(
      extendBody: (uiStyle.isGlass || imageThemeActive) && !useDesktopLayout,
      drawer: ready && contentAvailable ? drawer : null,
      appBar: showAppBar
          ? AppBar(
              toolbarHeight: edition == null ? null : 72,
              flexibleSpace: edition == null
                  ? null
                  : CustomPaint(
                      foregroundPainter: EditionMarks(edition),
                      child: scope?.artwork == null
                          ? const SizedBox.expand()
                          : Align(
                              alignment: Alignment.centerRight,
                              child: FractionallySizedBox(
                                widthFactor: .48,
                                heightFactor: 1,
                                child: ShaderMask(
                                  blendMode: BlendMode.dstIn,
                                  shaderCallback: (bounds) => const LinearGradient(
                                    colors: [Colors.transparent, Colors.black],
                                  ).createShader(bounds),
                                  child: scope!.artwork,
                                ),
                              ),
                            ),
                    ),
              leading: useDesktopLayout
                  ? IconButton(
                      key: guideTargets?.menuKey,
                      tooltip: desktopNavigationOpen ? '收起主导航' : '展开主导航',
                      icon: Icon(
                        desktopNavigationOpen
                            ? Icons.menu_open_rounded
                            : Icons.menu_rounded,
                      ),
                      onPressed: () =>
                          onDesktopNavigationChanged(!desktopNavigationOpen),
                    )
                  : Builder(
                      builder: (buttonContext) => IconButton(
                        key: guideTargets?.menuKey,
                        tooltip: '打开菜单',
                        icon: const Icon(Icons.menu_rounded),
                        onPressed: () =>
                            Scaffold.of(buttonContext).openDrawer(),
                      ),
                    ),
              title: Text(
                title,
                style: edition?.heading ?? const TextStyle(fontWeight: FontWeight.w700),
              ),
            )
          : null,
      body: GuildStyleBackdrop(
        child: !ready
            ? const Center(child: CircularProgressIndicator())
            : !contentAvailable
            ? (unavailableBody ?? const SizedBox.shrink())
            : useDesktopLayout
            ? Row(
                children: [
                  ClipRect(
                    child: AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeInOut,
                      alignment: Alignment.centerLeft,
                      child: desktopNavigationOpen
                          ? GuildStyledSurface(
                              role: GuildSurfaceRole.chrome,
                              backdropAvailable: false,
                              backgroundColor: Theme.of(
                                context,
                              ).colorScheme.surface,
                              child: SizedBox(
                                width: (width * 0.24)
                                    .clamp(248.0, 320.0)
                                    .toDouble(),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxHeight:
                                            MediaQuery.sizeOf(context).height *
                                            0.45,
                                      ),
                                      child: ListView(
                                        primary: false,
                                        shrinkWrap: true,
                                        padding: const EdgeInsets.fromLTRB(
                                          12,
                                          12,
                                          12,
                                          8,
                                        ),
                                        children: [
                                          for (
                                            var index = 0;
                                            index < tabs.length;
                                            index++
                                          )
                                            SpotlightTarget(
                                              targetKey: guideTargets?.tabKey(
                                                tabs[index].id,
                                              ),
                                              child: AppMenuTile(
                                                icon: tabs[index].icon,
                                                selectedIcon:
                                                    tabs[index].selectedIcon,
                                                title: tabs[index].label,
                                                selected:
                                                    !toolSelected &&
                                                    selectedIndex == index,
                                                onTap: () =>
                                                    onTabSelected(index),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const Divider(height: 1),
                                    Expanded(child: desktopToolMenu),
                                  ],
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeInOut,
                    width: desktopNavigationOpen ? 1 : 0,
                    child: const VerticalDivider(width: 1),
                  ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: desktopBody,
                    ),
                  ),
                ],
              )
            : mobileBody,
      ),
      floatingActionButton: ready && contentAvailable && !toolSelected
          ? floatingActionButton
          : null,
      bottomNavigationBar:
          !ready || !contentAvailable || tabs.length <= 1 || useDesktopLayout
          ? null
          : GuildStyledSurface(
              role: GuildSurfaceRole.chrome,
              backdropAvailable: uiStyle.isGlass,
              backgroundColor: imageThemeActive
                  ? Colors.transparent
                  : Theme.of(context).colorScheme.surfaceContainer,
              child: NavigationBar(
                backgroundColor: uiStyle.isClassic && !imageThemeActive
                    ? null
                    : Colors.transparent,
                elevation: imageThemeActive ? 0 : null,
                shadowColor: imageThemeActive ? Colors.transparent : null,
                surfaceTintColor: imageThemeActive ? Colors.transparent : null,
                selectedIndex: selectedIndex,
                onDestinationSelected: onTabSelected,
                destinations: [
                  for (final tab in tabs)
                    SpotlightTarget(
                      targetKey: guideTargets?.tabKey(tab.id),
                      child: NavigationDestination(
                        icon: Icon(tab.icon),
                        selectedIcon: Icon(tab.selectedIcon),
                        label: tab.label,
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

Widget buildLocalDataFailure(
  BuildContext context, {
  required VoidCallback onReturnToAccounts,
}) {
  final colors = Theme.of(context).colorScheme;
  return Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 56, color: colors.error),
            const SizedBox(height: 16),
            const Text(
              '本地工作数据读取失败',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 10),
            Text(
              '为避免用空数据覆盖已有内容，当前账号暂时不可编辑。请返回账号选择，检查本地文件或从其他设备重新加入。',
              style: TextStyle(color: colors.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onReturnToAccounts,
              icon: const Icon(Icons.arrow_back_rounded),
              label: const Text('返回账号选择'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Common composition for the already shared workspace chrome. Native and web
/// pass platform capabilities and callbacks, not their own menu or FAB widgets.
List<GuildWorkspaceTab> buildGuildWorkspaceTabs(
  List<WorkspaceTabSpec> specs,
  Widget Function(String id) buildPage,
) => [
  for (final spec in specs)
    GuildWorkspaceTab(
      id: spec.id,
      label: spec.label,
      icon: spec.icon,
      selectedIcon: spec.selectedIcon,
      page: buildPage(spec.id),
    ),
];

Widget buildGuildWorkspaceTabStack(List<GuildWorkspaceTab> tabs, int index) =>
    IndexedStack(
      index: index,
      children: [
        for (final tab in tabs)
          KeyedSubtree(key: ValueKey(tab.id), child: tab.page),
      ],
    );

Widget? buildGuildWorkspaceAddAction({
  required String tabId,
  required bool available,
  required QuickStartGuideTargets guideTargets,
  required Future<void> Function({required bool products}) onChooseAdd,
}) {
  if (!available) return null;
  return switch (tabId) {
    'orders' => FloatingActionButton.extended(
      key: guideTargets.addOrderKey,
      onPressed: () => unawaited(onChooseAdd(products: false)),
      icon: const Icon(Icons.add_rounded),
      label: const Text('新增排单'),
    ),
    'products' => FloatingActionButton.extended(
      key: guideTargets.addProductKey,
      onPressed: () => unawaited(onChooseAdd(products: true)),
      icon: const Icon(Icons.add_rounded),
      label: const Text('新增成品'),
    ),
    _ => null,
  };
}

class GuildWorkspaceMenus {
  GuildWorkspaceMenus({
    required ValueChanged<String> onOpenMobileTool,
    required ValueChanged<String> onSelectDesktopTool,
    required VoidCallback onShowTutorial,
    required bool showFeatureToggle,
    required bool showFocus,
    required bool showDesktopPet,
    required String accountSubtitle,
    required String? selectedTool,
  }) : drawer = AppDrawer(
         onSelectTool: onOpenMobileTool,
         onShowTutorial: onShowTutorial,
         showFeatureToggle: showFeatureToggle,
         showPetFocusEntry: showDesktopPet || showFocus,
         showDesktopPet: showDesktopPet,
         accountSubtitle: accountSubtitle,
       ),
       desktopMenu = AppToolMenu(
         onSelectTool: onSelectDesktopTool,
         onShowTutorial: onShowTutorial,
         showFeatureToggle: showFeatureToggle,
         showPetFocusEntry: showDesktopPet || showFocus,
         showDesktopPet: showDesktopPet,
         accountSubtitle: accountSubtitle,
         selectedTool: selectedTool == AppToolMenu.themeColorTool
             ? AppToolMenu.settingsTool
             : selectedTool,
         showTrailing: false,
         padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
       );

  final Widget drawer;
  final Widget desktopMenu;
}
