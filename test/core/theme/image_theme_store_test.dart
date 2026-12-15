import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_app/app/app_shell.dart';
import 'package:flutter_app/core/features/app_feature_store.dart';
import 'package:flutter_app/features/home/presentation/settings_common.dart';
import 'package:flutter_app/app/app_theme.dart';
import 'package:flutter_app/core/theme/app_theme_background.dart';
import 'package:flutter_app/core/theme/app_theme_palette.dart';
import 'package:flutter_app/core/theme/app_theme_store.dart';
import 'package:flutter_app/core/theme/app_ui_style.dart';
import 'package:flutter_app/core/theme/guild_visual_theme.dart';
import 'package:flutter_app/core/theme/guild_edition.dart';
import 'package:flutter_app/core/theme/guild_style_effects.dart';
import 'package:flutter_app/features/home/presentation/workspace_shell.dart';
import 'package:flutter_app/features/home/presentation/image_theme_page.dart';
import 'package:flutter_app/features/shared/presentation/summary_card_widgets.dart';
import 'package:flutter_app/features/orders/presentation/order_dashboard_page.dart';
import 'package:flutter_app/features/orders/state/order_store.dart';

class _MemoryThemeStore extends AppThemeStore {
  Map<String, dynamic>? initial;
  Map<String, dynamic>? saved;

  @override
  Future<Map<String, dynamic>?> readPersistedTheme() async => initial;

  @override
  Future<void> persistTheme(Map<String, dynamic> value) async {
    saved = Map<String, dynamic>.from(value);
  }
}

class _MemoryFeatures extends AppFeatureStore {
  @override
  Future<void> persistJson(Map<String, dynamic> value) async {}
}

void main() {
  testWidgets('edition controls follow abstract mode without closing settings', (tester) async {
    final store = _MemoryThemeStore();
    final features = _MemoryFeatures();
    addTearDown(store.dispose);
    addTearDown(features.dispose);
    await tester.pumpWidget(ListenableBuilder(
      listenable: Listenable.merge([features, store]),
      builder: (context, _) => GuildMaterialApp(
        themeStore: store,
        abstractMode: features.abstractMode,
        home: const Scaffold(body: Text('home')),
      ),
    ));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('home'))).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        body: SingleChildScrollView(
          child: GuildSettingsAppearanceCard(
            themeStore: store,
            featureStore: features,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    expect(find.text('特别风格'), findsNothing);
    await tap('抽象版');
    for (final item in GuildEdition.values) {
      await tap(item.label);
      expect(store.edition, item);
      expect(find.text('UI主题色'), findsNothing);
    }
    await tap('抽象版');
    expect(find.text('特别风格'), findsNothing);
    expect(find.text('UI主题色'), findsOneWidget);
    await tap('抽象版');
    expect(store.edition, GuildEdition.night);
    await tap('原有外观');
    expect(store.edition, isNull);
  });

  testWidgets('one image provider survives rebuilds and edition changes', (tester) async {
    final store = _MemoryThemeStore();
    addTearDown(store.dispose);
    await store.setImageBackground(
      base64: 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      name: 'art.png',
    );
    await store.setAppearanceMode(AppAppearanceMode.image);
    await store.setEdition(GuildEdition.press);

    Future<void> show(bool enabled) async {
      await tester.pumpWidget(GuildMaterialApp(
        themeStore: store,
        abstractMode: enabled,
        home: const Scaffold(body: Text('workspace')),
      ));
      await tester.pumpAndSettle();
    }

    await show(false);
    final original = tester.widget<Image>(find.byType(Image)).image;
    await show(false);
    expect(tester.widget<Image>(find.byType(Image)).image, same(original));
    await show(true);
    final scope = GuildEditionScope.maybeOf(tester.element(find.text('workspace')));
    expect((scope!.artwork as Image).image, same(original));
    await show(false);
    expect(tester.widget<Image>(find.byType(Image)).image, same(original));
    await store.clearImageBackground();
    await show(true);
    expect(GuildEditionScope.maybeOf(tester.element(find.text('workspace')))!.artwork, isNull);
  });

  testWidgets('special editions are gated and preserve the ordinary theme', (tester) async {
    final store = _MemoryThemeStore();
    addTearDown(store.dispose);
    await store.setStyle(AppUiStyle.bold);
    await store.setMode(ThemeMode.dark);
    Future<void> pump(bool enabled) async {
      await tester.pumpWidget(GuildMaterialApp(
        themeStore: store,
        abstractMode: enabled,
        home: const Scaffold(body: Text('workspace')),
      ));
      await tester.pumpAndSettle();
    }

    BuildContext workspace() => tester.element(find.text('workspace'));
    await pump(true);
    expect(GuildEditionScope.maybeOf(workspace())?.edition, isNull);
    for (final item in GuildEdition.values) {
      await store.setEdition(item);
      await pump(true);
      expect(Theme.of(workspace()).colorScheme.primary, item.colors.primary);
      expect(GuildEditionScope.maybeOf(workspace())?.artwork, isNull);
      await pump(false);
      expect(GuildEditionScope.maybeOf(workspace())?.edition, isNull);
      expect(GuildStyleTheme.of(workspace()).style, AppUiStyle.bold);
      expect(Theme.of(workspace()).brightness, Brightness.dark);
      final restored = _MemoryThemeStore()..initial = store.saved;
      await restored.load();
      expect(restored.edition, item);
      expect(restored.style, AppUiStyle.bold);
      restored.dispose();
    }
    await store.resetToDefaults();
    expect(store.edition, isNull);
    expect(store.saved, isNot(contains('edition')));
  });

  testWidgets('dashboard uses order card surfaces in every theme', (tester) async {
    final orders = OrderStore();
    final store = _MemoryThemeStore();
    addTearDown(orders.dispose);
    addTearDown(store.dispose);
    await store.load();

    Future<void> pump(ThemeData theme) async {
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
          body: OrderDashboardPanel(
            store: orders,
            rangeHours: 168,
            onOrderTap: (_) {},
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(SummaryCardSurface), findsOneWidget);
      final surface = tester.widget<SummaryCardSurface>(
        find.byType(SummaryCardSurface),
      );
      expect(surface.onTap, isNull);
      expect(surface.padding,
          const EdgeInsets.symmetric(horizontal: 8, vertical: 5));
      expect(tester.takeException(), isNull);
    }

    for (final style in AppUiStyle.values) {
      final theme = GuildVisualTheme.build(
        ColorScheme.fromSeed(seedColor: Colors.teal),
        style: style,
      );
      await pump(theme);
      if (!style.isClassic) {
        final effect = tester.widget<GuildSurfaceEffect>(
          find.byType(GuildSurfaceEffect),
        );
        expect(effect.style, style);
      }
    }

    await store.setImageBackground(
      base64: 'aW1hZ2U=',
      name: 'background.png',
    );
    await store.setAppearanceMode(AppAppearanceMode.image);
    for (final mode in AppImageBackgroundMode.values) {
      await store.setImageBackgroundMode(mode);
      final theme = GuildAppTheme.light(store);
      await pump(theme);
      final effect = tester.widget<GuildSurfaceEffect>(
        find.byType(GuildSurfaceEffect),
      );
      expect(effect.background.a, 0);
      expect(effect.surface, theme.extension<GuildStyleTheme>()!.surface);
      if (mode == AppImageBackgroundMode.cover) {
        expect(effect.surface.a, 0);
      } else {
        expect(effect.surface.a, lessThan(1));
        expect(find.byType(BackdropFilter), findsOneWidget);
      }
    }

    await tester.pumpWidget(const SizedBox.shrink());
  });


  test('image theme keeps the color theme settings intact', () async {
    final store = _MemoryThemeStore();
    await store.load();

    await store.setMode(ThemeMode.dark);
    await store.setPaletteId(AppThemePalettes.deepBlueVow.id);
    await store.setStyle(AppUiStyle.bold);

    await store.setImageBackground(
      base64: 'aW1hZ2U=',
      name: 'background.png',
    );
    await store.setImageBackgroundMode(AppImageBackgroundMode.cover);
    await store.setImageFitMode(AppImageFitMode.fill);
    await store.setImageFontColorValue(0xFF123456);
    await store.setAppearanceMode(AppAppearanceMode.image);

    expect(store.isImageThemeActive, isTrue);
    expect(store.imageBackgroundMode, AppImageBackgroundMode.cover);
    expect(store.imageFitMode, AppImageFitMode.fill);
    expect(store.imageFontColorValue, 0xFF123456);
    expect(store.saved?['appearanceMode'], 'image');
    expect(store.saved?['imageBackgroundMode'], 'cover');
    expect(store.saved?['imageFitMode'], 'fill');

    await store.setAppearanceMode(AppAppearanceMode.color);

    expect(store.mode, ThemeMode.dark);
    expect(store.paletteId, AppThemePalettes.deepBlueVow.id);
    expect(store.style, AppUiStyle.bold);
    expect(store.imageBackgroundBase64, 'aW1hZ2U=');
    expect(store.imageBackgroundName, 'background.png');

    await store.setAppearanceMode(AppAppearanceMode.image);
    expect(store.isImageThemeActive, isTrue);
    expect(store.paletteId, AppThemePalettes.deepBlueVow.id);
    expect(store.style, AppUiStyle.bold);
  });

  test('legacy image theme defaults to complete screen fit', () async {
    final store = _MemoryThemeStore()
      ..initial = <String, dynamic>{
        'appearanceMode': 'image',
        'imageBackgroundMode': 'glass',
        'imageBackgroundBase64': 'aW1hZ2U=',
        'imageBackgroundName': 'legacy.png',
      };

    await store.load();

    expect(store.imageFitMode, AppImageFitMode.fit);
  });

  test('full-cover image theme keeps outlined controls without shadow wash', () async {
    final store = _MemoryThemeStore();
    await store.load();
    await store.setImageBackground(
      base64: 'aW1hZ2U=',
      name: 'background.png',
    );
    await store.setImageBackgroundMode(AppImageBackgroundMode.cover);
    await store.setAppearanceMode(AppAppearanceMode.image);

    final theme = GuildAppTheme.light(store);
    final tokens = theme.extension<GuildStyleTheme>()!;
    final button = theme.filledButtonTheme.style!;

    expect(tokens.style, AppUiStyle.relief);
    expect(theme.cardTheme.color, Colors.transparent);
    expect(theme.cardTheme.elevation, 0);
    expect(theme.cardTheme.shadowColor, Colors.transparent);
    expect(theme.dialogTheme.elevation, 0);
    expect(theme.dialogTheme.shadowColor, Colors.transparent);
    expect(theme.popupMenuTheme.elevation, 0);
    expect(theme.popupMenuTheme.shadowColor, Colors.transparent);
    expect(theme.bottomSheetTheme.elevation, 0);
    expect(theme.bottomSheetTheme.modalElevation, 0);
    expect(theme.bottomSheetTheme.shadowColor, Colors.transparent);
    expect(theme.floatingActionButtonTheme.elevation, 0);
    expect(
      button.backgroundColor!.resolve(const <WidgetState>{}),
      Colors.transparent,
    );
    expect(
      button.side!.resolve(const <WidgetState>{})!.width,
      greaterThan(0),
    );
    expect(
      button.elevation!.resolve(const <WidgetState>{}),
      0,
    );
    expect(
      button.shadowColor!.resolve(const <WidgetState>{}),
      Colors.transparent,
    );
  });


  test('image theme surface channels always keep the background visible', () async {
    final store = _MemoryThemeStore();
    await store.load();
    await store.setImageBackground(
      base64: 'aW1hZ2U=',
      name: 'background.png',
    );
    await store.setAppearanceMode(AppAppearanceMode.image);

    await store.setImageBackgroundMode(AppImageBackgroundMode.cover);
    final cover = GuildAppTheme.light(store);
    expect(cover.colorScheme.surface.a, 0);
    expect(cover.colorScheme.surfaceContainer.a, 0);
    expect(cover.extension<GuildStyleTheme>()!.surface.a, 0);

    await store.setImageBackgroundMode(AppImageBackgroundMode.glass);
    final glass = GuildAppTheme.light(store);
    expect(glass.colorScheme.surface.a, greaterThan(0));
    expect(glass.colorScheme.surface.a, lessThan(1));
    expect(glass.colorScheme.surfaceContainer.a, greaterThan(0));
    expect(glass.colorScheme.surfaceContainer.a, lessThan(1));
    expect(glass.extension<GuildStyleTheme>()!.surface.a, lessThan(1));
  });

  testWidgets(
    'transparent relief surface never paints neumorphic shadow through image',
    (tester) async {
      const legacyShadows = <BoxShadow>[
        BoxShadow(
          color: Color(0xFFFDFDFD),
          offset: Offset(-6, -6),
          blurRadius: 12,
        ),
        BoxShadow(
          color: Color(0xFFA3B1C6),
          offset: Offset(6, 6),
          blurRadius: 12,
        ),
      ];

      Future<List<BoxDecoration>> pumpSurface(Color background) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: GuildSurfaceEffect(
                style: AppUiStyle.relief,
                role: GuildEffectRole.chrome,
                primary: Colors.blue,
                accent2: Colors.purple,
                accent3: Colors.orange,
                background: background,
                surface: Colors.transparent,
                surfaceAlt: Colors.transparent,
                foreground: Colors.blueGrey,
                borderColor: Colors.blue,
                borderWidth: 1,
                borderRadius: const BorderRadius.all(Radius.circular(16)),
                shadows: legacyShadows,
                glassBlur: 0,
                glassOpacity: 1,
                backdropAvailable: false,
                child: const SizedBox(width: 180, height: 72),
              ),
            ),
          ),
        );
        return tester
            .widgetList<DecoratedBox>(find.byType(DecoratedBox))
            .map((box) => box.decoration)
            .whereType<BoxDecoration>()
            .toList();
      }

      final imageCover = await pumpSurface(Colors.transparent);
      expect(
        imageCover.expand((decoration) => decoration.boxShadow ?? const []),
        isEmpty,
      );

      final normalRelief = await pumpSurface(const Color(0xFFE0E5EC));
      expect(
        normalRelief
            .expand((decoration) => decoration.boxShadow ?? const [])
            .isNotEmpty,
        isTrue,
        reason: '普通浮雕模式必须保持原来的阴影',
      );
    },
  );

  testWidgets('image-theme preview reuses the real styled surface', (
    tester,
  ) async {
    final store = _MemoryThemeStore();
    await store.load();
    await store.setImageBackground(
      // 1x1 transparent PNG; the preview only needs a decodable image.
      base64:
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      name: 'preview.png',
    );
    await store.setImageBackgroundMode(AppImageBackgroundMode.cover);
    await store.setAppearanceMode(AppAppearanceMode.image);

    await tester.pumpWidget(
      MaterialApp(
        theme: GuildAppTheme.light(store),
        home: ImageThemePage(store: store),
      ),
    );
    await tester.pump();

    expect(find.text('全图覆盖模式'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('全图覆盖模式'),
        matching: find.byType(GuildStyledSurface),
      ),
      findsOneWidget,
      reason: '设置页示例必须复用实际控件表面，不能再手写一套假预览',
    );
  });

  testWidgets('overlapping image-glass surfaces do not share a backdrop key', (
    tester,
  ) async {
    Widget surface(GuildEffectRole role, Color background) =>
        GuildSurfaceEffect(
          style: AppUiStyle.glass,
          role: role,
          primary: Colors.blue,
          accent2: Colors.purple,
          accent3: Colors.orange,
          background: background,
          surface: Colors.white.withValues(alpha: 0.32),
          surfaceAlt: Colors.white.withValues(alpha: 0.24),
          foreground: Colors.black,
          borderColor: Colors.white.withValues(alpha: 0.42),
          borderWidth: 1,
          borderRadius: const BorderRadius.all(Radius.circular(16)),
          shadows: const <BoxShadow>[],
          glassBlur: 12,
          glassOpacity: 0.32,
          backdropAvailable: true,
          child: const SizedBox(width: 80, height: 40),
        );

    Future<List<BackdropFilter>> pumpSurfaces(Color background) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                Positioned(
                  left: 10,
                  top: 10,
                  child: surface(GuildEffectRole.content, background),
                ),
                Positioned(
                  left: 30,
                  top: 20,
                  child: surface(GuildEffectRole.content, background),
                ),
                Positioned(
                  left: 50,
                  top: 30,
                  child: surface(GuildEffectRole.emphasized, background),
                ),
              ],
            ),
          ),
        ),
      );
      return tester.widgetList<BackdropFilter>(
        find.byType(BackdropFilter),
      ).toList();
    }

    final imageFilters = await pumpSurfaces(Colors.transparent);
    expect(imageFilters, hasLength(3));
    expect(
      imageFilters.every((filter) => filter.backdropGroupKey == null),
      isTrue,
      reason: '滚动时卡片、控件会相互重叠，不能共享整页的背景滤镜键',
    );

    // Existing non-image glass styles keep their established grouped path.
    final colorFilters = await pumpSurfaces(const Color(0xFFF0EFF5));
    expect(colorFilters, hasLength(3));
    expect(colorFilters[0].backdropGroupKey, isNotNull);
    expect(
      colorFilters[0].backdropGroupKey,
      same(colorFilters[1].backdropGroupKey),
    );
    expect(
      colorFilters[2].backdropGroupKey,
      isNot(same(colorFilters[0].backdropGroupKey)),
    );
  });

  testWidgets('image-glass card action has readable text on translucent fill', (
    tester,
  ) async {
    final store = _MemoryThemeStore();
    await store.load();
    await store.setImageBackground(
      base64: 'aW1hZ2U=',
      name: 'background.png',
    );
    await store.setImageBackgroundMode(AppImageBackgroundMode.glass);
    await store.setImageFontColorValue(0xFF6784CA);
    await store.setAppearanceMode(AppAppearanceMode.image);

    await tester.pumpWidget(
      MaterialApp(
        theme: GuildAppTheme.light(store),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 240,
              child: ResponsiveCardActionButton(
                label: '确认节点',
                icon: Icons.check_circle_outline_rounded,
                onPressed: () {},
              ),
            ),
          ),
        ),
      ),
    );

    final surface = tester.widget<GuildStyledSurface>(
      find.byType(GuildStyledSurface),
    );
    expect(surface.role, GuildSurfaceRole.emphasized);
    expect(surface.backgroundColor!.a, greaterThan(0));
    expect(surface.backgroundColor!.a, lessThan(1));
    expect(surface.backgroundColor, isNot(store.imageFontColor));

    final action = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(
      action.style!.foregroundColor!.resolve(const <WidgetState>{}),
      store.imageFontColor,
    );
    expect(find.text('确认节点'), findsOneWidget);
  });

  testWidgets('image themes do not repaint a synthetic backdrop over the image', (
    tester,
  ) async {
    final store = _MemoryThemeStore();
    await store.load();
    await store.setImageBackground(
      base64: 'aW1hZ2U=',
      name: 'background.png',
    );
    await store.setAppearanceMode(AppAppearanceMode.image);

    for (final mode in AppImageBackgroundMode.values) {
      await store.setImageBackgroundMode(mode);
      await tester.pumpWidget(
        MaterialApp(
          theme: GuildAppTheme.light(store),
          home: const Scaffold(
            body: GuildStyleBackdrop(
              child: SizedBox.expand(),
            ),
          ),
        ),
      );
      expect(
        find.byType(GuildBackdropEffect),
        findsNothing,
        reason: '${mode.label} must show the imported image directly',
      );
    }
  });

  testWidgets('image theme keeps the four-tab bottom navigation on the image', (
    tester,
  ) async {
    final store = _MemoryThemeStore();
    await store.load();
    await store.setImageBackground(
      base64: 'aW1hZ2U=',
      name: 'background.png',
    );
    await store.setImageBackgroundMode(AppImageBackgroundMode.cover);
    await store.setAppearanceMode(AppAppearanceMode.image);
    final theme = GuildAppTheme.light(store);

    final tabs = <GuildWorkspaceTab>[
      for (var index = 0; index < 4; index++)
        GuildWorkspaceTab(
          id: 'tab$index',
          label: 'Tab $index',
          icon: Icons.circle_outlined,
          selectedIcon: Icons.circle,
          page: const SizedBox.expand(),
        ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: GuildWorkspaceShell(
          tabs: tabs,
          selectedIndex: 0,
          onTabSelected: (_) {},
          title: '排单',
          ready: true,
          contentAvailable: true,
          mobileBody: const SizedBox.expand(),
          desktopBody: const SizedBox.expand(),
          drawer: const SizedBox.shrink(),
          desktopToolMenu: const SizedBox.shrink(),
          desktopNavigationOpen: false,
          onDesktopNavigationChanged: (_) {},
          toolSelected: false,
        ),
      ),
    );

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    final navigation = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(scaffold.extendBody, isTrue);
    expect(navigation.backgroundColor, Colors.transparent);

    final effects = tester.widgetList<GuildSurfaceEffect>(
      find.byType(GuildSurfaceEffect),
    );
    expect(
      effects.any(
        (effect) =>
            effect.role == GuildEffectRole.chrome &&
            effect.surface.a == 0,
      ),
      isTrue,
    );
  });



  test('image theme component surfaces preserve the image surface alpha', () async {
    final store = _MemoryThemeStore();
    await store.load();
    await store.setImageBackground(
      base64: 'aW1hZ2U=',
      name: 'background.png',
    );
    await store.setAppearanceMode(AppAppearanceMode.image);

    for (final mode in AppImageBackgroundMode.values) {
      await store.setImageBackgroundMode(mode);
      final theme = GuildAppTheme.light(store);
      final tokens = theme.extension<GuildStyleTheme>()!;
      final expectedSurface = tokens.surface;
      final expectedAlt = tokens.surfaceAlt;

      expect(theme.appBarTheme.backgroundColor, expectedSurface);
      expect(theme.navigationBarTheme.backgroundColor, expectedSurface);
      expect(theme.dialogTheme.backgroundColor, expectedSurface);
      expect(theme.popupMenuTheme.color, expectedSurface);
      expect(theme.bottomSheetTheme.backgroundColor, expectedSurface);
      expect(theme.bottomSheetTheme.modalBackgroundColor, expectedSurface);
      expect(theme.inputDecorationTheme.fillColor, expectedAlt);
      expect(theme.snackBarTheme.backgroundColor, expectedAlt);

      final menuBackground =
          theme.dropdownMenuTheme.menuStyle?.backgroundColor?.resolve({});
      expect(menuBackground, expectedAlt);

      if (mode == AppImageBackgroundMode.cover) {
        expect(expectedSurface.a, 0);
        expect(expectedAlt.a, 0);
      } else {
        expect(expectedSurface.a, greaterThan(0));
        expect(expectedSurface.a, lessThan(1));
        expect(expectedAlt.a, greaterThan(0));
        expect(expectedAlt.a, lessThan(1));
      }
    }
  });

  testWidgets('image glass uses the supplied translucent surface instead of generic white fill', (
    tester,
  ) async {
    const suppliedSurface = Color(0x33777777);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GuildSurfaceEffect(
            style: AppUiStyle.glass,
            role: GuildEffectRole.chrome,
            primary: Colors.blue,
            accent2: Colors.purple,
            accent3: Colors.orange,
            background: Colors.transparent,
            surface: suppliedSurface,
            surfaceAlt: suppliedSurface,
            foreground: Colors.black,
            borderColor: Colors.blue,
            borderWidth: 1,
            borderRadius: BorderRadius.all(Radius.circular(16)),
            shadows: const <BoxShadow>[],
            glassBlur: 16,
            glassOpacity: 0.55,
            backdropAvailable: true,
            child: SizedBox(width: 120, height: 60),
          ),
        ),
      ),
    );

    final decorations = tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .toList();
    expect(
      decorations.any((decoration) => decoration.color == suppliedSurface),
      isTrue,
    );
    expect(
      decorations.any(
        (decoration) => decoration.color == Colors.white.withValues(alpha: 0.60),
      ),
      isFalse,
    );
  });

  testWidgets('Android edge-to-edge is scoped to image theme only', (
    tester,
  ) async {
    const channel = MethodChannel('app.image_theme_system_ui');
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });

    try {
      final store = _MemoryThemeStore();
      await store.load();

      Widget app() => GuildMaterialApp(
            themeStore: store,
            home: const Scaffold(body: SizedBox.expand()),
          );

      await tester.pumpWidget(app());
      await tester.pump();
      expect(
        calls,
        isEmpty,
        reason: '普通主题启动时不应主动接管 Android 系统栏',
      );

      await store.setImageBackground(
        base64:
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        name: 'background.png',
      );
      await store.setAppearanceMode(AppAppearanceMode.image);
      await tester.pumpWidget(app());
      await tester.pump();
      expect(calls, <String>['enterImageTheme']);

      await store.setAppearanceMode(AppAppearanceMode.color);
      await tester.pumpWidget(app());
      await tester.pump();
      expect(
        calls,
        <String>['enterImageTheme', 'exitImageTheme'],
        reason: '退出图片主题后必须恢复进入前的 Android window 状态',
      );
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('image theme makes Android system bars transparent', (
    tester,
  ) async {
    final store = _MemoryThemeStore();
    await store.load();
    await store.setImageBackground(
      base64:
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      name: 'background.png',
    );
    await store.setAppearanceMode(AppAppearanceMode.image);

    await tester.pumpWidget(
      GuildMaterialApp(
        themeStore: store,
        home: const Scaffold(body: SizedBox.expand()),
      ),
    );
    await tester.pump();

    final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find.byType(AnnotatedRegion<SystemUiOverlayStyle>).first,
    );
    expect(region.value.statusBarColor, Colors.transparent);
    expect(region.value.systemNavigationBarColor, Colors.transparent);
    expect(region.value.systemNavigationBarDividerColor, Colors.transparent);
    expect(region.value.systemNavigationBarContrastEnforced, isFalse);
  });

  test('reset returns to color theme without deleting image theme data', () async {
    final store = _MemoryThemeStore();
    await store.load();
    await store.setImageBackground(
      base64: 'aW1hZ2U=',
      name: 'background.png',
    );
    await store.setImageFitMode(AppImageFitMode.fill);
    await store.setImageFontColorValue(0xFFABCDEF);
    await store.setAppearanceMode(AppAppearanceMode.image);

    await store.resetToDefaults();

    expect(store.appearanceMode, AppAppearanceMode.color);
    expect(store.imageBackgroundBase64, 'aW1hZ2U=');
    expect(store.imageFitMode, AppImageFitMode.fill);
    expect(store.imageFontColorValue, 0xFFABCDEF);
  });
}
