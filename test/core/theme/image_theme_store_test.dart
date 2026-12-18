import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:image/image.dart' as img;
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_app/app/app_shell.dart';
import 'package:flutter_app/app/app_theme.dart';
import 'package:flutter_app/core/theme/app_theme_background.dart';
import 'package:flutter_app/core/theme/app_theme_palette.dart';
import 'package:flutter_app/core/theme/app_theme_store.dart';
import 'package:flutter_app/core/theme/app_ui_style.dart';
import 'package:flutter_app/core/theme/guild_visual_theme.dart';
import 'package:flutter_app/core/theme/guild_image_backdrop.dart';
import 'package:flutter_app/features/home/presentation/app_drawer.dart';
import 'package:flutter_app/core/theme/guild_style_effects.dart';
import 'package:flutter_app/features/home/presentation/workspace_shell.dart';
import 'package:flutter_app/features/home/presentation/image_theme_page.dart';
import 'package:flutter_app/features/shared/presentation/summary_card_widgets.dart';
import 'package:flutter_app/features/orders/presentation/order_dashboard_page.dart';
import 'package:flutter_app/features/orders/state/order_store.dart';
import 'package:flutter_app/features/orders/domain/queue_order.dart';
import 'package:flutter_app/features/statistics/presentation/statistics_page.dart';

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

void main() {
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
    await store.setImageBackgroundOpacity(0.65);
    await store.setImageFontColorValue(0xFF123456);
    await store.setAppearanceMode(AppAppearanceMode.image);

    expect(store.isImageThemeActive, isTrue);
    expect(store.imageBackgroundMode, AppImageBackgroundMode.cover);
    expect(store.imageFontColorValue, 0xFF123456);
    expect(store.saved?['appearanceMode'], 'image');
    expect(store.saved?['imageBackgroundMode'], 'cover');
    expect(store.saved?['imageFitMode'], 'fill');
    expect(store.imageBackgroundOpacity, 0.65);
    expect(store.saved?['imageBackgroundOpacity'], 0.65);
    final reopened = _MemoryThemeStore()..initial = store.saved;
    addTearDown(reopened.dispose);
    await reopened.load();
    expect(reopened.imageBackgroundOpacity, 0.65);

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

  test('legacy image theme without a saved fit remains readable', () async {
    final store = _MemoryThemeStore()
      ..initial = <String, dynamic>{
        'appearanceMode': 'image',
        'imageBackgroundMode': 'glass',
        'imageBackgroundBase64': 'aW1hZ2U=',
        'imageBackgroundName': 'legacy.png',
      };

    await store.load();

    expect(store.imageBackgroundOpacity, 1.0);
    await store.setImageBackgroundOpacity(0.8);
    expect(store.saved?['imageFitMode'], 'fill');
  });

  test('old local fit preferences are ignored and saved as fill', () async {
    final store = _MemoryThemeStore()
      ..initial = {'imageFitMode': 'fit'};
    addTearDown(store.dispose);
    await store.load();
    await store.setImageBackgroundOpacity(0.5);
    expect(store.saved?['imageFitMode'], 'fill');
    final reopened = _MemoryThemeStore()..initial = store.saved;
    addTearDown(reopened.dispose);
    await reopened.load();
    expect(reopened.imageBackgroundOpacity, 0.5);
    expect(reopened.workspaceImageTheme?['imageFitMode'], 'fill');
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

    expect(find.text('图片适配'), findsNothing);
    expect(find.text('完整适应'), findsNothing);
    expect(tester.widget<GuildBackgroundImage>(
      find.byType(GuildBackgroundImage),
    ).fit, BoxFit.cover);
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

  test('background base color migrates once and remains independent of font', () async {
    for (final font in [0xFFFFFFFF, 0xFF000000]) {
      final store = _MemoryThemeStore()
        ..initial = {'imageFontColorValue': font};
      addTearDown(store.dispose);
      await store.load();
      expect(store.imageBackgroundDarkBase, font == 0xFFFFFFFF);
      await store.setImageBackgroundDarkBase(false);
      await store.setImageFontColorValue(0xFFFFFFFF);
      await store.setMode(ThemeMode.dark);
      expect(store.imageBackgroundBaseColor, Colors.white);
      expect(store.saved!['imageBackgroundDarkBase'], isFalse);
      final reopened = _MemoryThemeStore()..initial = store.saved;
      addTearDown(reopened.dispose);
      await reopened.load();
      expect(reopened.imageBackgroundBaseColor, Colors.white);
    }
  });

  testWidgets('shared background repaints actual pixels on opacity changes',
      (tester) async {
    final source = img.Image(width: 8, height: 8);
    img.fill(source, color: img.ColorRgb8(0, 0, 0));
    final image = MemoryImage(Uint8List.fromList(img.encodePng(source)));
    final boundaryKey = GlobalKey();
    final opacity = ValueNotifier<double>(1);
    addTearDown(opacity.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: RepaintBoundary(
          key: boundaryKey,
          child: SizedBox.square(
            dimension: 80,
            child: ValueListenableBuilder<double>(
              valueListenable: opacity,
              builder: (context, value, child) => GuildBackgroundImage(
                image: image,
                baseColor: Colors.white,
                opacity: value,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.runAsync(() async {
      await precacheImage(image, tester.element(find.byType(GuildBackgroundImage)));
    });
    await tester.pumpAndSettle();

    Future<int> redAtCenter() async {
      final boundary = boundaryKey.currentContext!.findRenderObject()
          as RenderRepaintBoundary;
      final red = await tester.runAsync(() async {
        final frame = await boundary.toImage();
        try {
          final pixels = (await frame.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          return pixels.getUint8((40 * frame.width + 40) * 4);
        } finally {
          frame.dispose();
        }
      });
      return red!;
    }

    expect(await redAtCenter(), closeTo(0, 2));
    for (final value in [0.35, 0.72, 0.15, 1.0]) {
      opacity.value = value;
      await tester.pump();
      expect(await redAtCenter(), closeTo(255 * (1 - value), 2),
          reason: 'Changing opacity must repaint even when image and layout stay unchanged.');
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('background transparency previews continuously and saves on release', (
    tester,
  ) async {
    final store = _MemoryThemeStore();
    addTearDown(store.dispose);
    await store.load();
    await store.setImageBackground(
      base64:
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      name: 'preview.png',
    );
    await store.setAppearanceMode(AppAppearanceMode.image);
    await tester.pumpWidget(MaterialApp(
      home: ImageThemePage(store: store),
    ));
    await tester.pump();
    final slider = find.byType(Slider);
    expect(tester.widget<Slider>(slider).value, 0);
    tester.widget<Slider>(slider).onChanged!(40);
    await tester.pump();
    expect(tester.widget<Image>(find.byType(Image)).opacity!.value, 0.6);
    expect(store.imageBackgroundOpacity, 1.0);
    tester.widget<Slider>(slider).onChangeEnd!(40);
    await tester.pump();
    expect(store.imageBackgroundOpacity, 0.6);
    expect(store.saved!['imageBackgroundOpacity'], 0.6);

    final backdrop = find.byWidgetPredicate(
      (widget) => widget is ColoredBox && widget.child is Image,
    );
    expect(tester.widget<ColoredBox>(backdrop).color, Colors.black);
    await tester.ensureVisible(find.text('白底'));
    await tester.tap(find.text('白底'));
    await tester.pumpAndSettle();
    expect(store.imageBackgroundDarkBase, isFalse);
    // The ListView lazily removes the preview when scrolled to the selector.
    tester.state<ScrollableState>(find.byType(Scrollable).first)
        .position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(backdrop, findsOneWidget);
    expect(tester.widget<ColoredBox>(backdrop).color, Colors.white);
    expect(store.imageBackgroundOpacity, 0.6);

    for (final mode in AppImageBackgroundMode.values) {
      await store.setImageBackgroundMode(mode);
      await tester.pumpWidget(GuildMaterialApp(
        themeStore: store,
        home: const Scaffold(body: SizedBox.expand()),
      ));
      await tester.pump();
      expect(tester.widget<Image>(find.byType(Image)).opacity!.value, 0.6);
      expect(tester.widget<ColoredBox>(backdrop).color, Colors.white);
    }
    await tester.pumpWidget(const SizedBox.shrink());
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

  testWidgets('image theme drawer and navigation reuse the window backdrop', (
    tester,
  ) async {
    final store = _MemoryThemeStore();
    addTearDown(store.dispose);
    await store.load();
    await store.setImageBackground(
      base64:
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      name: 'overlay.png',
    );
    await store.setAppearanceMode(AppAppearanceMode.image);
    await store.setImageBackgroundDarkBase(false);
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
    final scaffoldKey = GlobalKey<ScaffoldState>();
    for (final mode in AppImageBackgroundMode.values) {
      await store.setImageBackgroundMode(mode);
      await tester.pumpWidget(GuildMaterialApp(
        themeStore: store,
        home: Builder(builder: (context) {
          return Scaffold(
            key: scaffoldKey,
            extendBody: true,
            body: const ColoredBox(
              color: Colors.red,
              child: SizedBox.expand(),
            ),
            drawer: AppDrawer(
              onSelectTool: (_) {},
              onShowTutorial: () {},
              showFeatureToggle: true,
              showPetFocusEntry: true,
              showDesktopPet: false,
            ),
            bottomNavigationBar: GuildStyledSurface(
              role: GuildSurfaceRole.chrome,
              backdropAvailable: mode == AppImageBackgroundMode.glass,
              child: NavigationBar(
                backgroundColor: Colors.transparent,
                destinations: [
                  for (final tab in tabs)
                    NavigationDestination(icon: Icon(tab.icon), label: tab.label),
                ],
              ),
            ),
          );
        }),
      ));
      await tester.pumpAndSettle();
      final target = tester.widget<CompositedTransformTarget>(
        find.byType(CompositedTransformTarget),
      );
      final bottom = find.descendant(
        of: find.byType(GuildImageOverlay),
        matching: find.byType(CompositedTransformFollower),
      );
      expect(bottom, findsOneWidget);
      expect(tester.widget<CompositedTransformFollower>(bottom).link, target.link);
      scaffoldKey.currentState!.openDrawer();
      await tester.pumpAndSettle();
      final followers = tester.widgetList<CompositedTransformFollower>(
        find.byType(CompositedTransformFollower),
      );
      expect(followers, hasLength(2));
      expect(followers.every((item) => identical(item.link, target.link)), isTrue);
      final images = tester.widgetList<Image>(find.byType(Image)).toList();
      expect(images, hasLength(3));
      expect(images.every((item) => item.image == images.first.image), isTrue);
      expect(tester.takeException(), isNull);
      scaffoldKey.currentState!.closeDrawer();
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const SizedBox.shrink());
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



  test('image statistics derive distinct platform tones from the font color', () async {
    final store = _MemoryThemeStore();
    addTearDown(store.dispose);
    await store.load();
    await store.setImageBackground(
      base64: 'aW1hZ2U=',
      name: 'background.png',
    );
    await store.setAppearanceMode(AppAppearanceMode.image);
    final byFont = <int, List<Color>>{};
    for (final mode in AppImageBackgroundMode.values) {
      await store.setImageBackgroundMode(mode);
      for (final font in [
        0xFF15102E, 0xFFFFFFFF, 0xFF000000, 0xFFDB478B, 0xFF165A42,
      ]) {
        await store.setImageFontColorValue(font);
        final theme = GuildAppTheme.light(store);
        final colors = [
          for (final platform in CommissionPlatform.values)
            statisticsPlatformColor(theme, platform),
        ];
        expect(colors.map((color) => color.toARGB32()).toSet(),
            hasLength(CommissionPlatform.values.length));
        _expectSeparatedChartColors(colors);
        _expectStatisticsContrast(theme, colors);
        final reference = byFont.putIfAbsent(font, () => colors);
        expect(colors, reference);
        expect(theme.colorScheme.onSurface, Color(font));
        final seed = HSLColor.fromColor(Color(font));
        for (final color in colors) {
          final actual = HSLColor.fromColor(color);
          if (seed.saturation == 0) {
            expect(actual.saturation, closeTo(0, 0.01));
          } else {
            final delta = (actual.hue - seed.hue).abs();
            final hueDistance = delta > 180 ? 360 - delta : delta;
            expect(hueDistance, lessThanOrEqualTo(27));
          }
        }
      }
    }
    expect(byFont[0xFF15102E], isNot(equals(byFont[0xFFDB478B])));
    expect(byFont[0xFF000000], isNot(equals(byFont[0xFFFFFFFF])));
  });

  test('all preset color themes separate six platform chart colors', () async {
    final store = _MemoryThemeStore();
    addTearDown(store.dispose);
    await store.load();
    for (final palette in AppThemePalettes.all) {
      await store.setPaletteId(palette.id);
      for (final style in AppUiStyle.values) {
        await store.setStyle(style);
        for (final theme in [
          GuildAppTheme.light(store), GuildAppTheme.dark(store),
        ]) {
          final colors = statisticsPlatformColors(theme);
          final reason = '${palette.name} / ${style.label} / ${theme.brightness}';
          _expectSeparatedChartColors(colors, reason: reason);
          _expectStatisticsContrast(theme, colors, reason: reason);
        }
      }
    }
  });

  test('near-identical custom theme accents produce distinct harmonious tones', () {
    for (final brightness in Brightness.values) {
      for (final seed in [
        const Color(0xFF747B71), const Color(0xFF777777),
        Colors.black, Colors.white, const Color(0xFFD34C9A),
      ]) {
        final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness)
            .copyWith(primary: seed, secondary: seed, tertiary: seed);
        final theme = ThemeData(colorScheme: scheme);
        final colors = [
          for (final platform in CommissionPlatform.values)
            statisticsPlatformColor(theme, platform),
        ];
        _expectSeparatedChartColors(colors);
        _expectStatisticsContrast(theme, colors);
        final reference = HSLColor.fromColor(seed);
        for (final color in colors) {
          final hsl = HSLColor.fromColor(color);
          if (reference.saturation == 0) {
            expect(hsl.saturation, closeTo(0, 0.01));
          } else {
            final delta = (hsl.hue - reference.hue).abs();
            expect(delta > 180 ? 360 - delta : delta, lessThanOrEqualTo(27));
          }
        }
      }
    }
  });

  test('mid-tone custom surfaces keep all chart marks readable', () {
    for (final brightness in Brightness.values) {
      final scheme = ColorScheme.fromSeed(
        seedColor: Colors.grey, brightness: brightness,
      ).copyWith(
        primary: Colors.grey,
        secondary: Colors.grey,
        tertiary: Colors.grey,
        surface: const Color(0xFFAAAAAA),
      );
      final theme = ThemeData(colorScheme: scheme);
      final colors = statisticsPlatformColors(theme);
      expect(colors.map((color) => color.toARGB32()).toSet(),
          hasLength(CommissionPlatform.values.length));
      _expectStatisticsContrast(theme, colors);
      for (var i = 0; i < colors.length; i++) {
        for (var j = 0; j < i; j++) {
          expect((colors[i].r - colors[j].r).abs(), greaterThanOrEqualTo(0.069));
        }
      }
    }
  });

  test('signed chart colors separate even when the theme uses its error hue', () {
    for (final brightness in Brightness.values) {
      for (final seed in [Colors.red, Colors.white, Colors.black, Colors.grey]) {
        final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
        final theme = ThemeData(colorScheme: scheme.copyWith(primary: scheme.error));
        _expectStatisticsContrast(theme, statisticsPlatformColors(theme));
      }
    }
  });

  test('already distinct color themes retain their existing chart palette', () {
    final scheme = ColorScheme.fromSeed(seedColor: Colors.red).copyWith(
      primary: const Color(0xFFC00000),
      secondary: const Color(0xFF007000),
      tertiary: const Color(0xFF0000C0),
    );
    final theme = ThemeData(colorScheme: scheme);
    expect([
      for (final platform in CommissionPlatform.values)
        statisticsPlatformColor(theme, platform),
    ], [
      scheme.primary, scheme.secondary, scheme.tertiary,
      Color.lerp(scheme.primary, scheme.secondary, 0.5)!,
      Color.lerp(scheme.secondary, scheme.tertiary, 0.5)!,
      Color.lerp(scheme.tertiary, scheme.primary, 0.5)!,
    ]);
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
    await store.setImageFontColorValue(0xFFABCDEF);
    await store.setAppearanceMode(AppAppearanceMode.image);

    await store.resetToDefaults();

    expect(store.appearanceMode, AppAppearanceMode.color);
    expect(store.imageBackgroundBase64, 'aW1hZ2U=');
    expect(store.imageFontColorValue, 0xFFABCDEF);
  });
}

void _expectSeparatedChartColors(List<Color> colors, {String? reason}) {
  expect(colors.map((color) => color.toARGB32()).toSet(),
      hasLength(CommissionPlatform.values.length), reason: reason);
  expect(colors.every((color) => color.a == 1), isTrue, reason: reason);
  for (var i = 0; i < colors.length; i++) {
    for (var j = i + 1; j < colors.length; j++) {
      final a = colors[i];
      final b = colors[j];
      final gaps = [(a.r - b.r).abs(), (a.g - b.g).abs(), (a.b - b.b).abs()];
      expect(gaps.any((gap) => gap >= 0.109), isTrue,
          reason: '${reason ?? "custom"}: platforms $i and $j');
    }
  }
}

void _expectStatisticsContrast(ThemeData theme, List<Color> colors, {String? reason}) {
  double contrast(Color a, Color b) {
    final x = a.computeLuminance();
    final y = b.computeLuminance();
    return x > y ? (x + 0.05) / (y + 0.05) : (y + 0.05) / (x + 0.05);
  }

  final surface = statisticsChartSurface(theme);
  for (final color in colors) {
    expect(contrast(color, surface), greaterThanOrEqualTo(2.0), reason: reason);
    final track = Color.alphaBlend(statisticsTrackColor(theme, color), surface);
    expect(contrast(color, track), greaterThanOrEqualTo(2.0), reason: reason);
  }

  final bars = statisticsTrendColors(theme);
  expect(contrast(bars.positive, surface), greaterThanOrEqualTo(2.0), reason: reason);
  expect(contrast(bars.negative, surface), greaterThanOrEqualTo(2.0), reason: reason);
  final gaps = [
    (bars.positive.r - bars.negative.r).abs(),
    (bars.positive.g - bars.negative.g).abs(),
    (bars.positive.b - bars.negative.b).abs(),
  ];
  expect(gaps.any((gap) => gap >= 0.109), isTrue, reason: reason);
}
