import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_app/core/theme/app_theme_store.dart';
import 'package:flutter_app/core/theme/app_ui_style.dart';
import 'package:flutter_app/core/theme/guild_edition.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'native appearance files preserve and clear the edition independently',
    () async {
      final dir = await Directory.systemTemp.createTemp('guild-appearance-');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'getApplicationSupportDirectory');
        return dir.path;
      });
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await dir.delete(recursive: true);
      });

      final first = AppThemeStore();
      final reopened = AppThemeStore();
      final reset = AppThemeStore();
      for (final store in [first, reopened, reset]) {
        addTearDown(store.dispose);
      }
      await first.setStyle(AppUiStyle.bold);
      await first.setEdition(GuildEdition.cyanotype);
      await reopened.load();
      expect(reopened.style, AppUiStyle.bold);
      expect(reopened.edition, GuildEdition.cyanotype);
      await reopened.setEdition(null);
      await reset.load();
      expect(reset.edition, isNull);
      expect(reset.style, AppUiStyle.bold);
    },
  );
}
