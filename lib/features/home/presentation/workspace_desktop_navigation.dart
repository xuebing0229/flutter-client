import 'dart:async';

import 'package:flutter/material.dart';

/// Native nested desktop navigator, shared by every workspace host.
/// Narrow screens still push editors on the main navigator.
mixin WorkspaceDesktopNavigation<T extends StatefulWidget> on State<T> {
  String? desktopToolSelection;

  bool _guidePreviewRouteOpen = false;
  bool _guidePreviewUsesDesktopNavigator = false;
  bool _guidePreviewIsEditor = false;
  GlobalKey<NavigatorState> _desktopContentNavigatorKey =
      GlobalKey<NavigatorState>();
  late _DesktopContentNavigatorObserver _desktopContentNavigatorObserver;
  bool _desktopContentHasNestedRoute = false;
  bool _desktopRootRefreshPending = false;
  bool desktopAddEditorOpen = false;

  void initializeWorkspaceDesktopNavigation() {
    _desktopContentNavigatorObserver = _DesktopContentNavigatorObserver(
      _onDesktopNavigatorNestedStateChanged,
    );
  }

  void disposeWorkspaceDesktopNavigation() {
    _desktopContentNavigatorObserver.deactivate();
  }

  bool get desktopEditorBlocksAdd =>
      desktopAddEditorOpen || _desktopContentHasNestedRoute ||
      _desktopRootRefreshPending;

  /// Same native route reset on either a tab or a tool selection.
  void selectWorkspaceTab(VoidCallback selectTab) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      selectTab();
      desktopToolSelection = null;
      desktopAddEditorOpen = false;
      replaceDesktopContentNavigator();
    });
  }

  void selectWorkspaceTool(String? tool) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      desktopToolSelection = tool;
      desktopAddEditorOpen = false;
      replaceDesktopContentNavigator();
    });
  }

  void openWorkspaceMobileTool(String tool, Widget Function(String) buildPage) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => buildPage(tool)),
    );
  }

  /// Close an unavailable tool, otherwise retain the current editor when
  /// feature settings change. Tab availability is resolved by the host.
  void refreshWorkspaceFeatureNavigation({
    required VoidCallback repairTab,
    required bool petFocusAvailable,
    required String petFocusTool,
  }) {
    setState(() {
      repairTab();
      if (!petFocusAvailable && desktopToolSelection == petFocusTool) {
        desktopToolSelection = null;
        replaceDesktopContentNavigator();
      } else {
        refreshDesktopCollectionRootIfNeeded();
      }
    });
  }

  void hideWorkspaceFeatureToggle({
    required bool Function() hide,
    required String tool,
  }) {
    if (!mounted || !hide()) return;
    setState(() {
      if (desktopToolSelection == tool) {
        desktopToolSelection = null;
        replaceDesktopContentNavigator();
      }
    });
  }

  Future<void> finishWorkspaceGuide({
    required VoidCallback clearGuidedOrder,
    required VoidCallback openOrders,
  }) async {
    await closeGuidePreviewRoute();
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(clearGuidedOrder);
    openOrders();
    await WidgetsBinding.instance.endOfFrame;
  }

  Widget buildWorkspaceDesktopContent({
    required Widget tabBody,
    required Widget Function(String) buildToolPage,
  }) => Navigator(
    key: _desktopContentNavigatorKey,
    observers: <NavigatorObserver>[_desktopContentNavigatorObserver],
    onGenerateRoute: (_) => MaterialPageRoute<void>(
      builder: (_) => desktopToolSelection == null
          ? tabBody
          : KeyedSubtree(
              key: ValueKey('desktop-tool-$desktopToolSelection'),
              child: buildToolPage(desktopToolSelection!),
            ),
    ),
  );

  Future<void> closeGuidePreviewRoute() async {
    if (!_guidePreviewRouteOpen || !mounted) return;
    final navigator = _guidePreviewUsesDesktopNavigator
        ? _desktopContentNavigatorKey.currentState
        : Navigator.of(context);
    if (navigator?.canPop() ?? false) {
      navigator!.pop();
    }
    final wasEditor = _guidePreviewIsEditor;
    _guidePreviewRouteOpen = false;
    _guidePreviewUsesDesktopNavigator = false;
    _guidePreviewIsEditor = false;
    if (wasEditor && mounted) {
      setState(() => desktopAddEditorOpen = false);
    }
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<void> pushGuidePreviewPage(
    Widget page, {
    bool editor = false,
  }) async {
    if (!mounted) return;
    final useDesktopLayout = MediaQuery.sizeOf(context).width >= 900;
    final route = MaterialPageRoute<void>(builder: (_) => page);
    final desktopNavigator =
        useDesktopLayout ? _desktopContentNavigatorKey.currentState : null;
    if (desktopNavigator != null) {
      if (editor) setState(() => desktopAddEditorOpen = true);
      unawaited(desktopNavigator.push(route));
      _guidePreviewRouteOpen = true;
      _guidePreviewUsesDesktopNavigator = true;
      _guidePreviewIsEditor = editor;
    } else {
      unawaited(Navigator.of(context).push(route));
      _guidePreviewRouteOpen = true;
      _guidePreviewUsesDesktopNavigator = false;
      _guidePreviewIsEditor = false;
    }
    await WidgetsBinding.instance.endOfFrame;
  }

  Future<void> pushWorkspaceOrderEditor(Route<void> route) async {
    if (!mounted) return;
    final useDesktopLayout = MediaQuery.sizeOf(context).width >= 900;
    final desktopNavigator =
        useDesktopLayout ? _desktopContentNavigatorKey.currentState : null;
    if (desktopNavigator != null) {
      setState(() => desktopAddEditorOpen = true);
      try {
        await desktopNavigator.push(route);
      } finally {
        if (mounted) setState(() => desktopAddEditorOpen = false);
      }
    } else {
      await Navigator.of(context).push(route);
    }
  }

  void replaceDesktopContentNavigator() {
    _desktopContentNavigatorObserver.deactivate();
    _desktopContentNavigatorKey = GlobalKey<NavigatorState>();
    _desktopContentNavigatorObserver = _DesktopContentNavigatorObserver(
      _onDesktopNavigatorNestedStateChanged,
    );
    _desktopContentHasNestedRoute = false;
    _desktopRootRefreshPending = false;
  }

  void refreshDesktopCollectionRootIfNeeded() {
    // Do not throw the user out of an open detail/editor when settings arrive
    // from the other device. Refresh the retained root as soon as they return.
    if (_desktopContentHasNestedRoute || desktopToolSelection != null) {
      _desktopRootRefreshPending = true;
      return;
    }
    replaceDesktopContentNavigator();
  }

  void _onDesktopNavigatorNestedStateChanged(bool hasNestedRoute) {
    if (!mounted) return;
    if (_desktopContentHasNestedRoute != hasNestedRoute) {
      setState(() => _desktopContentHasNestedRoute = hasNestedRoute);
    }
    if (!hasNestedRoute &&
        _desktopRootRefreshPending &&
        desktopToolSelection == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _desktopContentHasNestedRoute ||
            desktopToolSelection != null) {
          return;
        }
        setState(replaceDesktopContentNavigator);
      });
    }
  }
}

class _DesktopContentNavigatorObserver extends NavigatorObserver {
  _DesktopContentNavigatorObserver(this.onNestedStateChanged);

  final ValueChanged<bool> onNestedStateChanged;
  int _routeCount = 0;
  bool _active = true;

  void deactivate() {
    _active = false;
  }

  void _notify() {
    if (_active) onNestedStateChanged(_routeCount > 1);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routeCount += 1;
    _notify();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_routeCount > 0) _routeCount -= 1;
    _notify();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_routeCount > 0) _routeCount -= 1;
    _notify();
  }

  @override
  void didReplace({
    Route<dynamic>? newRoute,
    Route<dynamic>? oldRoute,
  }) {
    _notify();
  }
}
