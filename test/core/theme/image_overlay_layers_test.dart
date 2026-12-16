import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_app/core/theme/guild_image_backdrop.dart';
import 'package:flutter_app/core/theme/guild_layered_material.dart';

void main() {
  testWidgets('image overlay hides lower UI pixels and respects layer order', (
    tester,
  ) async {
    final boundaryKey = GlobalKey();
    final imageBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );

    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: SizedBox(
          width: 320,
          height: 480,
          child: RepaintBoundary(
            key: boundaryKey,
            child: GuildImageBackground(
              bytes: imageBytes,
              baseColor: Colors.white,
              opacity: 0,
              fit: BoxFit.cover,
              child: const Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: Colors.red),
                  Positioned(
                    left: 0, right: 0, bottom: 0, height: 80,
                    child: GuildImageOverlay(
                      child: ColoredBox(color: Color(0x330000FF)),
                    ),
                  ),
                  Positioned(
                    left: 0, top: 0, bottom: 0, width: 200,
                    child: GuildImageOverlay(
                      child: SizedBox.expand(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final images = find.byType(Image);
    expect(images, findsNWidgets(3));
    final windowRect = tester.getRect(images.first);
    for (final image in images.evaluate()) {
      expect(tester.getRect(find.byWidget(image.widget)), windowRect);
    }

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(boundaryKey),
    );
    final samples = await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        Color sample(int x, int y) {
          final offset = (y * image.width + x) * 4;
          return Color.fromARGB(
            data.getUint8(offset + 3), data.getUint8(offset),
            data.getUint8(offset + 1), data.getUint8(offset + 2),
          );
        }
        return [
          sample(100, 200), // Drawer covers the red page.
          sample(100, 440), // Drawer covers the navigation bar too.
          sample(270, 200), // Uncovered page is untouched.
          sample(270, 440), // Navigation bar covers the red page.
        ];
      } finally {
        image.dispose();
      }
    });
    expect(samples, [
      Colors.white,
      Colors.white,
      const Color(0xFFF44336),
      const Color(0xFFCCCCFF),
    ]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('native modal controls attach only to their own Material', (
    tester,
  ) async {
    final imageBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(
        dialogTheme: const DialogThemeData(
          backgroundColor: Colors.transparent,
        ),
        popupMenuTheme: const PopupMenuThemeData(color: Colors.transparent),
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: Colors.transparent,
          modalBackgroundColor: Colors.transparent,
        ),
      ),
      builder: (context, child) => GuildImageBackground(
        bytes: imageBytes,
        baseColor: Colors.white,
        opacity: 0,
        fit: BoxFit.cover,
        child: child!,
      ),
      home: Scaffold(
        body: Builder(builder: (context) {
          return Column(
            children: [
              TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const GuildAlertDialog(
                    title: Text('测试弹窗'),
                    content: Text('弹窗内容'),
                  ),
                ),
                child: const Text('打开弹窗'),
              ),
              guildPopupMenuButton<int>(
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 1, child: Text('菜单内容')),
                ],
                child: const Text('打开菜单'),
              ),
              TextButton(
                onPressed: () => showGuildModalBottomSheet<void>(
                  context: context,
                  builder: (_) => const SizedBox(
                    height: 100,
                    child: Center(child: Text('底部弹层')),
                  ),
                ),
                child: const Text('打开弹层'),
              ),
            ],
          );
        }),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(GuildMaterialBackdrop), findsNothing);
    await tester.tap(find.text('打开弹窗'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byType(GuildMaterialBackdrop), findsOneWidget);
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.text('弹窗内容'))).pop();
    await tester.pumpAndSettle();

    final menuButton = tester.widget<PopupMenuButton<int>>(
      find.byType(PopupMenuButton<int>),
    );
    expect(menuButton.popUpAnimationStyle, AnimationStyle.noAnimation);
    await tester.tap(find.text('打开菜单'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(GuildMaterialBackdrop), findsOneWidget);
    final menuContext = tester.element(find.text('菜单内容'));
    expect(ModalRoute.of(menuContext)!.animation!.status,
        AnimationStatus.completed);
    await tester.tap(find.text('菜单内容'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('打开弹层'));
    await tester.pumpAndSettle();
    expect(find.byType(GuildMaterialBackdrop), findsOneWidget);
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.text('底部弹层'))).pop();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('ordinary color themes keep native popup animation', (tester) async {
    const custom = AnimationStyle(duration: Duration(milliseconds: 200));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            guildPopupMenuButton<int>(
              itemBuilder: (_) => const [
                PopupMenuItem(value: 1, child: Text('Default item')),
              ],
              child: const Text('Default menu'),
            ),
            guildPopupMenuButton<int>(
              popUpAnimationStyle: custom,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 1, child: Text('Custom item')),
              ],
              child: const Text('Custom menu'),
            ),
          ],
        ),
      ),
    ));
    final buttons = tester.widgetList<PopupMenuButton<int>>(
      find.byType(PopupMenuButton<int>),
    ).toList();
    expect(buttons[0].popUpAnimationStyle, isNull);
    expect(buttons[1].popUpAnimationStyle, custom);
    await tester.pumpWidget(const SizedBox.shrink());
  });

}
