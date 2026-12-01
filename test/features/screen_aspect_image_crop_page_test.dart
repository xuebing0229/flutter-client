import 'dart:typed_data';

import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_app/features/shared/presentation/screen_aspect_image_crop_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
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
