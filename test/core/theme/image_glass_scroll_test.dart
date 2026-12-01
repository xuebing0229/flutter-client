import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_app/app/app_shell.dart';
import 'package:flutter_app/core/theme/app_theme_background.dart';
import 'package:flutter_app/core/theme/app_theme_store.dart';
import 'package:flutter_app/core/theme/guild_visual_theme.dart';

class _MemoryThemeStore extends AppThemeStore {
  @override
  Future<Map<String, dynamic>?> readPersistedTheme() async => null;

  @override
  Future<void> persistTheme(Map<String, dynamic> value) async {}
}

void main() {
  testWidgets(
    'Android image glass disables stretch on native and web only in glass mode',
    (tester) async {
      final previousPlatform = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        final store = _MemoryThemeStore();
        addTearDown(store.dispose);
        await store.load();
        await store.setImageBackground(
          base64:
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          name: 'scroll.png',
        );
        await store.setAppearanceMode(AppAppearanceMode.image);

        Widget app() => GuildMaterialApp(
              themeStore: store,
              home: Scaffold(
                body: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    GuildContentPanel(child: SizedBox(height: 200)),
                  ],
                ),
              ),
            );

        await store.setImageBackgroundMode(AppImageBackgroundMode.glass);
        await tester.pumpWidget(app());
        final glassApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
        expect(glassApp.scrollBehavior, isNotNull);
        expect(find.byType(StretchingOverscrollIndicator), findsNothing);
        expect(find.byType(BackdropFilter), findsOneWidget);

        final gesture = await tester.startGesture(
          tester.getCenter(find.byType(GuildContentPanel)),
        );
        await gesture.moveBy(const Offset(0, 150));
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byType(StretchingOverscrollIndicator), findsNothing);
        expect(find.byType(BackdropFilter), findsOneWidget);
        await gesture.up();
        await tester.pumpAndSettle();

        await store.setImageBackgroundMode(AppImageBackgroundMode.cover);
        await tester.pumpWidget(app());
        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).scrollBehavior,
          isNull,
        );

        await store.setAppearanceMode(AppAppearanceMode.color);
        await tester.pumpWidget(app());
        expect(
          tester.widget<MaterialApp>(find.byType(MaterialApp)).scrollBehavior,
          isNull,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        debugDefaultTargetPlatformOverride = previousPlatform;
      }
    },
  );
}
