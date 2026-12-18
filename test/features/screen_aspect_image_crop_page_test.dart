import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_app/core/theme/app_theme_background.dart';
import 'package:flutter_app/core/theme/guild_image_backdrop.dart';
import 'package:flutter_app/features/shared/presentation/screen_aspect_image_crop_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('current device crop uses actual window ratio even when rotated', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const landscapePhone = Size(840, 360);
    expect(AppBackgroundTarget.mobile.cropRatio(landscapePhone), 840 / 360);
    expect(AppBackgroundTarget.desktop.cropRatio(landscapePhone), 16 / 9);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    const portraitDesktop = Size(520, 900);
    expect(AppBackgroundTarget.desktop.cropRatio(portraitDesktop), 520 / 900);
    expect(AppBackgroundTarget.mobile.cropRatio(portraitDesktop), 9 / 16);
  });

  testWidgets('Android crop uses future edge-to-edge window, not fitted viewport',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(imageThemeSystemUiChannel, (call) async {
      expect(call.method, 'imageThemeWindowSize');
      return <int>[1080, 2400];
    });
    try {
      late BuildContext cropContext;
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (context) {
          cropContext = context;
          return const SizedBox.shrink();
        }),
      ));
      final size = await imageThemeWindowSize(cropContext);
      expect(size.aspectRatio, closeTo(1080 / 2400, 0.00001));
      expect(AppBackgroundTarget.mobile.cropRatio(size), closeTo(0.45, 0.00001));
      expect(AppBackgroundTarget.desktop.cropRatio(size), 16 / 9);
    } finally {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(imageThemeSystemUiChannel, null);
    }
  });

  testWidgets('active image theme uses painted bounds rather than route media size',
      (tester) async {
    final bytes = Uint8List.fromList(img.encodePng(img.Image(width: 2, height: 2)));
    late BuildContext cropContext;
    const bounds = Size(240, 480);
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox.fromSize(
          size: bounds,
          child: GuildImageBackground(
            bytes: bytes,
            baseColor: Colors.black,
            opacity: 1,
            fit: BoxFit.cover,
            child: Builder(builder: (context) {
              cropContext = context;
              return const SizedBox.expand();
            }),
          ),
        ),
      ),
    ));
    expect(MediaQuery.sizeOf(cropContext), isNot(bounds));
    expect(await imageThemeWindowSize(cropContext), bounds);
  });

  testWidgets('color theme uses the root window before the image is applied',
      (tester) async {
    tester.view.physicalSize = const Size(1230, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      late BuildContext cropContext;
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(800, 450)),
          child: Builder(builder: (context) {
            cropContext = context;
            return const SizedBox.expand();
          }),
        ),
      ));
      expect(MediaQuery.sizeOf(cropContext), const Size(800, 450));
      final size = await imageThemeWindowSize(cropContext);
      expect(size, const Size(1230, 700));
      expect(AppBackgroundTarget.desktop.cropRatio(size), 1230 / 700);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('cover preserves the entire crop at its original window ratio', () {
    const crop = Size(1080, 2400);
    const window = Size(360, 800);
    final fit = applyBoxFit(BoxFit.cover, crop, window);
    expect(fit.source, crop);
    expect(fit.destination, window);
  });

  test('window resizing crops temporarily without distorting the image', () {
    const crop = Size(1920, 1080);
    for (final window in [
      const Size(1600, 900),
      const Size(1000, 900),
      const Size(1600, 600),
      const Size(1600, 900),
    ]) {
      final fit = applyBoxFit(BoxFit.cover, crop, window);
      expect(fit.destination, window);
      expect(fit.source.aspectRatio, closeTo(window.aspectRatio, 0.000001));
      if (window.aspectRatio == crop.aspectRatio) {
        expect(fit.source, crop);
      }
    }
  });


  testWidgets('mobile crop edges move and resize, image pinches and pans without switching',
      (tester) async {
    final image = Uint8List.fromList(
      img.encodePng(img.Image(width: 400, height: 300)),
    );
    final crop = find.byType(Crop);
    final picture = find.descendant(of: crop, matching: find.byType(Image));
    final dots = find.descendant(of: crop, matching: find.byType(DotControl));
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: ScreenAspectImageCropPage(
          image: image,
          aspectRatio: 9 / 16,
          title: '手机端背景',
          showGestureHint: false,
        ),
      ));
      for (var attempt = 0; attempt < 100; attempt++) {
        if (picture.evaluate().isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    expect(dots, findsNWidgets(4));
    Rect frame() => Rect.fromPoints(
      tester.getCenter(dots.at(0)), tester.getCenter(dots.at(3)),
    );
    expect(tester.widget<Crop>(crop).interactive, isTrue);
    expect(tester.widget<Crop>(crop).fixCropRect, isFalse);
    final initial = frame();
    await tester.dragFrom(Offset(initial.center.dx, initial.top), const Offset(40, 0));
    await tester.pump();
    final moved = frame();
    expect(moved.center.dx, greaterThan(initial.center.dx));
    expect(moved.width, closeTo(initial.width, 0.01));
    expect(moved.height, closeTo(initial.height, 0.01));
    await tester.dragFrom(moved.topLeft, const Offset(24, 42));
    await tester.pump();
    final resized = frame();
    expect(resized.width, lessThan(moved.width));
    expect(resized.size.aspectRatio, closeTo(9 / 16, 0.01));

    expect(find.text('图片'), findsNothing);
    expect(find.text('裁剪框'), findsNothing);
    final initialWidth = tester.widget<Image>(picture).width!;
    final center = resized.center;
    final first = await tester.startGesture(center - const Offset(25, 0), pointer: 1);
    final second = await tester.startGesture(
      center + const Offset(25, 0), pointer: 2,
    );
    await first.moveBy(const Offset(-30, 0));
    await second.moveBy(const Offset(30, 0));
    await tester.pump();
    await first.moveBy(const Offset(-25, 0));
    await second.moveBy(const Offset(25, 0));
    await tester.pump();
    await first.up();
    await second.up();
    expect(tester.widget<Image>(picture).width!, greaterThan(initialWidth));
    final imagePosition = tester.getTopLeft(picture);
    await tester.dragFrom(resized.center, const Offset(45, 0));
    await tester.pump();
    expect(tester.getTopLeft(picture).dx, greaterThan(imagePosition.dx));
    expect(frame(), resized);
    await tester.dragFrom(Offset(resized.center.dx, resized.top), const Offset(-40, 0));
    await tester.pump();
    expect(frame().center.dx, lessThan(resized.center.dx));
    expect(frame().width, closeTo(resized.width, 0.01));
    expect(frame().height, closeTo(resized.height, 0.01));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });


  testWidgets('desktop crop can zoom using the existing mouse wheel gesture',
      (tester) async {
    expect(defaultTargetPlatform, TargetPlatform.windows);
    // A spatial gradient lets the test compare the exported image with
    // the exact region shown in the crop frame, not just its aspect ratio.
    final source = img.Image(width: 400, height: 300);
    const window = Size(900, 480);
    tester.view.physicalSize = window;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (var y = 0; y < source.height; y++) {
      for (var x = 0; x < source.width; x++) {
        source.setPixelRgb(x, y, x * 255 ~/ 399, y * 255 ~/ 299, 0);
      }
    }
    final image = Uint8List.fromList(img.encodePng(source));
    Uint8List? saved;
    final picture = find.descendant(
      of: find.byType(Crop),
      matching: find.byType(Image),
    );
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: Builder(builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                final size = await imageThemeWindowSize(context);
                if (!context.mounted) return;
                saved = await showScreenAspectImageCropper(
                  context: context,
                  image: image,
                  targetAspectRatio: AppBackgroundTarget.desktop.cropRatio(size),
                );
              },
              child: const Text('打开裁剪'),
            ),
          ),
        )),
      ));
      await tester.tap(find.text('打开裁剪'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      // The package parses the source asynchronously before showing its image.
      for (var attempt = 0; attempt < 100; attempt++) {
        if (picture.evaluate().isNotEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    expect(find.textContaining('滚轮向上放大'), findsOneWidget);
    expect(find.textContaining('双指缩放'), findsNothing);
    expect(picture, findsOneWidget);
    final initial = tester.widget<Image>(picture).width!;
    final center = tester.getCenter(find.byType(Crop));
    await tester.sendEventToBinding(PointerScrollEvent(
      kind: PointerDeviceKind.mouse,
      position: center,
      scrollDelta: const Offset(0, -120),
    ));
    await tester.pump();
    final enlarged = tester.widget<Image>(picture).width!;
    expect(enlarged, greaterThan(initial));
    await tester.sendEventToBinding(PointerScrollEvent(
      kind: PointerDeviceKind.mouse,
      position: center,
      scrollDelta: const Offset(0, 120),
    ));
    await tester.pump();
    expect(tester.widget<Image>(picture).width!, lessThan(enlarged));

    // Keep a zoomed, off-center selection: this is the case where a second
    // zoom or a stale crop rectangle would produce visibly different art.
    await tester.sendEventToBinding(PointerScrollEvent(
      kind: PointerDeviceKind.mouse,
      position: center,
      scrollDelta: const Offset(0, -120),
    ));
    await tester.pump();
    final dots = find.descendant(
      of: find.byType(Crop), matching: find.byType(DotControl),
    );
    Rect frame() => Rect.fromPoints(
      tester.getCenter(dots.at(0)), tester.getCenter(dots.at(3)),
    );
    await tester.dragFrom(frame().center, const Offset(25, 10));
    await tester.pump();
    final selection = frame();
    final displayed = tester.getRect(picture);
    expect(displayed.contains(selection.center), isTrue);

    // Save through the same button used in the real background settings.
    await tester.runAsync(() async {
      await tester.tap(find.text('使用这张'));
      await tester.pump();
      for (var attempt = 0; attempt < 100 && saved == null; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    expect(saved, isNotNull);
    final result = img.decodeImage(saved!)!;
    expect(selection.size.aspectRatio, closeTo(window.aspectRatio, 0.000001));
    // The library exports integer pixel coordinates. Only its unavoidable
    // subpixel rounding may change the fitted region, not a second crop.
    final exportedSize = Size(result.width.toDouble(), result.height.toDouble());
    final fitted = applyBoxFit(BoxFit.cover, exportedSize, window);
    expect(fitted.destination, window);
    expect(exportedSize.width - fitted.source.width, lessThanOrEqualTo(3));
    expect(exportedSize.height - fitted.source.height, lessThanOrEqualTo(3));
    expect(result.width,
        closeTo(selection.width / displayed.width * source.width, 3));
    expect(result.height,
        closeTo(selection.height / displayed.height * source.height, 3));
    for (final fraction in [0.2, 0.5, 0.8]) {
      final point = selection.topLeft +
          Offset(selection.width * fraction, selection.height * fraction);
      final expectedX = (point.dx - displayed.left) / displayed.width;
      final expectedY = (point.dy - displayed.top) / displayed.height;
      final pixel = result.getPixel(
        (result.width * fraction).floor(),
        (result.height * fraction).floor(),
      );
      expect(pixel.r.toDouble(), closeTo(expectedX * 255, 4));
      expect(pixel.g.toDouble(), closeTo(expectedY * 255, 4));
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
