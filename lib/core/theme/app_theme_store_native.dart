import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'app_theme_store_core.dart';

class AppThemeStore extends AppThemeStoreCore {
  AppThemeStore({super.backgroundAssets});

  Future<void> _persistTail = Future<void>.value();

  // Preserve the original standalone files. The remaining appearance fields
  // share one JSON document so newly added settings round-trip automatically.
  static const _standalone = {
    'mode': 'theme-mode.txt',
    'paletteId': 'theme-palette.txt',
    'customPalettes': 'theme-custom-palettes.json',
    'style': 'ui-style.txt',
  };
  static const _appearanceFile = 'theme-image.json';

  Future<Directory?> _directory() async {
    try {
      return await getApplicationSupportDirectory();
    } on MissingPlatformDirectoryException {
      return null;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<Map<String, dynamic>?> readPersistedTheme() async {
    final directory = await _directory();
    if (directory == null) return null;

    // An unreadable file should not prevent other preferences from loading.
    Future<Object?> read(String name) async {
      final file = File('${directory.path}/$name');
      try {
        if (!await file.exists()) return null;
        final text = await file.readAsString();
        return name.endsWith('.json') ? jsonDecode(text) : text.trim();
      } on FileSystemException {
        return null;
      } on FormatException {
        return null;
      }
    }

    final result = <String, dynamic>{};
    for (final entry in _standalone.entries) {
      final value = await read(entry.value);
      if (value != null) result[entry.key] = value;
    }
    if (!result.containsKey('style')) {
      final legacy = await read('ui-texture.txt');
      if (legacy != null) result['legacyTexture'] = legacy;
    }
    final appearance = await read(_appearanceFile);
    if (appearance is Map<String, dynamic>) {
      for (final entry in appearance.entries) {
        if (!_standalone.containsKey(entry.key) &&
            entry.key != 'legacyTexture') {
          result[entry.key] = entry.value;
        }
      }
    }
    return result.isEmpty ? null : result;
  }

  @override
  Future<void> persistTheme(Map<String, dynamic> value) {
    final operation = _persistTail.then<void>((_) async {
      final directory = await _directory();
      if (directory == null) return;
      final appearance = Map<String, dynamic>.of(value);
      final files = <String, String>{};
      for (final entry in _standalone.entries) {
        final field = appearance.remove(entry.key);
        files[entry.value] = field is String ? field : jsonEncode(field);
      }
      files[_appearanceFile] = jsonEncode(appearance);
      try {
        await directory.create(recursive: true);
        await Future.wait([
          for (final entry in files.entries)
            File(
              '${directory.path}/${entry.key}',
            ).writeAsString(entry.value, flush: true),
        ]);
      } on FileSystemException {
        // Appearance changes remain usable for the current session.
      }
    });
    _persistTail = operation;
    return operation;
  }
}
