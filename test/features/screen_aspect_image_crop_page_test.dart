import 'dart:typed_data';

import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_app/features/shared/presentation/screen_aspect_image_crop_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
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
    final image = Uint8List.fromList(
      img.encodePng(img.Image(width: 400, height: 300)),
    );
    final picture = find.descendant(
      of: find.byType(Crop),
      matching: find.byType(Image),
    );
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: ScreenAspectImageCropPage(
          image: image,
          aspectRatio: 16 / 9,
          title: '裁切背景图',
        ),
      ));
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
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
