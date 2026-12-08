import 'dart:convert';

import '../web/web_platform_bridge.dart';
import 'app_theme_store_core.dart';
import 'app_theme_background.dart';

class AppThemeStore extends AppThemeStoreCore {
  AppThemeStore({super.backgroundAssets});

  static const String _storageKey = 'adventurers-guild.pwa.theme.v2';
  static const String _imageAssetKey = 'appearance/theme-background-v1';

  String? _cachedImageBase64;
  final _cachedScopedImages = <AppBackgroundTarget, String?>{};
  Future<void> _persistTail = Future<void>.value();

  @override
  Future<Map<String, dynamic>?> readPersistedTheme() async {
    try {
      final source = webStorageGet(_storageKey);
      if (source == null || source.trim().isEmpty) return null;
      final decoded = jsonDecode(source);
      if (decoded is! Map) return null;
      final result = <String, dynamic>{
        for (final entry in decoded.entries)
          entry.key.toString(): entry.value,
      };
      final imageBytes = await webAssetRead(_imageAssetKey);
      if (imageBytes != null && imageBytes.isNotEmpty) {
        _cachedImageBase64 = base64Encode(imageBytes);
        result['imageBackgroundBase64'] = _cachedImageBase64;
      }
      final scoped = result['scopedBackgrounds'];
      if (scoped is Map) {
        for (final target in AppBackgroundTarget.values) {
          final slot = scoped[target.name];
          if (slot is! Map) continue;
          final bytes = await webAssetRead('$_imageAssetKey/${target.name}');
          if (bytes != null && bytes.isNotEmpty) {
            slot['base64'] = _cachedScopedImages[target] = base64Encode(bytes);
          }
        }
      }
      return result;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> persistTheme(Map<String, dynamic> value) {
    final operation = _persistTail.then<void>((_) async {
    try {
      final imageBase64 = value['imageBackgroundBase64'];
      final normalizedImage =
          imageBase64 is String && imageBase64.isNotEmpty ? imageBase64 : null;
      if (normalizedImage != _cachedImageBase64) {
        if (normalizedImage == null) {
          await webAssetDelete(_imageAssetKey);
        } else {
          await webAssetWrite(_imageAssetKey, base64Decode(normalizedImage));
        }
        _cachedImageBase64 = normalizedImage;
      }

      final settings = Map<String, dynamic>.from(value)
        ..remove('imageBackgroundBase64');
      final scoped = value['scopedBackgrounds'];
      final metadata = <String, dynamic>{};
      for (final target in AppBackgroundTarget.values) {
        final slot = scoped is Map ? scoped[target.name] : null;
        final base64 = slot is Map ? slot['base64'] as String? : null;
        if (base64 != _cachedScopedImages[target]) {
          final key = '$_imageAssetKey/${target.name}';
          if (base64 == null) {
            await webAssetDelete(key);
          } else {
            await webAssetWrite(key, base64Decode(base64));
          }
          _cachedScopedImages[target] = base64;
        }
        if (slot is Map) {
          metadata[target.name] = Map<String, dynamic>.from(slot)..remove('base64');
        }
      }
      settings['scopedBackgrounds'] = metadata;
      webStorageSet(_storageKey, jsonEncode(settings));
    } catch (_) {
      // Appearance changes remain usable for the current browser session.
    }
    });
    _persistTail = operation;
    return operation;
  }
}
