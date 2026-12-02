import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../features/orders/data/order_reference_image_store.dart';

import 'app_theme_background.dart';
import 'app_theme_palette.dart';
import 'app_ui_style.dart';

abstract class AppThemeStoreCore extends ChangeNotifier {
  AppThemeStoreCore({OrderReferenceImageStore? backgroundAssets})
      : _backgroundAssets = backgroundAssets ?? OrderReferenceImageStore();

  static const int defaultImageFontColorValue = 0xFFFFFFFF;

  ThemeMode _mode = ThemeMode.system;
  String _paletteId = AppThemePalettes.guildOriginal.id;
  AppUiStyle _style = AppUiStyle.classic;
  AppAppearanceMode _appearanceMode = AppAppearanceMode.color;
  AppImageBackgroundMode _imageBackgroundMode = AppImageBackgroundMode.glass;
  AppImageFitMode _imageFitMode = AppImageFitMode.fit;
  String? _imageBackgroundBase64;
  String? _imageBackgroundName;
  int _imageFontColorValue = defaultImageFontColorValue;
  String? _imageThemeAccountId;
  ThemeBackgroundAsset? _workspaceBackground;
  bool _workspaceImageThemeKnown = false;
  ({String accountId, String path, Future<void> future})? _backgroundRead;
  final OrderReferenceImageStore _backgroundAssets;
  final List<AppThemePalette> _customPalettes = <AppThemePalette>[];

  ThemeMode get mode => _mode;
  String get paletteId => _paletteId;
  AppUiStyle get style => _style;
  AppAppearanceMode get appearanceMode => _appearanceMode;
  AppImageBackgroundMode get imageBackgroundMode => _imageBackgroundMode;
  AppImageFitMode get imageFitMode => _imageFitMode;
  String? get imageBackgroundBase64 => _imageBackgroundBase64;
  String? get imageBackgroundName => _imageBackgroundName;
  int get imageFontColorValue => _imageFontColorValue;
  Color get imageFontColor => Color(_imageFontColorValue);
  String? get workspaceBackgroundPath => _workspaceBackground?.path;

  Map<String, dynamic>? get workspaceImageTheme => !_workspaceImageThemeKnown
      ? null
      : <String, dynamic>{
          'appearanceMode': _appearanceMode.id,
          'imageBackgroundMode': _imageBackgroundMode.id,
          'imageFitMode': _imageFitMode.id,
          'imageFontColorValue': _imageFontColorValue,
          'asset': _workspaceBackground?.toJson(),
        };
  bool get hasImageBackground =>
      _imageBackgroundBase64 != null && _imageBackgroundBase64!.isNotEmpty;
  bool get isImageThemeActive =>
      _appearanceMode == AppAppearanceMode.image && hasImageBackground;
  List<AppThemePalette> get customPalettes =>
      List<AppThemePalette>.unmodifiable(_customPalettes);

  AppThemePalette get palette =>
      _paletteById(_paletteId) ?? AppThemePalettes.guildOriginal;

  bool containsPaletteId(String id) => _paletteById(id) != null;

  List<Map<String, dynamic>> exportCustomPalettes() => <Map<String, dynamic>>[
        for (final palette in _customPalettes) palette.toCustomJson(),
      ];

  AppThemePalette? _paletteById(String id) {
    for (final palette in _customPalettes) {
      if (palette.id == id) return palette;
    }
    if (AppThemePalettes.containsId(id)) return AppThemePalettes.byId(id);
    return null;
  }

  Future<void> load() async {
    final raw = await readPersistedTheme();
    if (raw == null) {
      notifyListeners();
      return;
    }

    try {
      final modeName = raw['mode'];
      _mode = switch (modeName) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

      _customPalettes.clear();
      final custom = raw['customPalettes'];
      if (custom is List) {
        for (final item in custom) {
          final palette = AppThemePalette.fromCustomJson(item);
          if (palette != null) _customPalettes.add(palette);
        }
      }

      final paletteId = raw['paletteId'];
      _paletteId = paletteId is String && _paletteById(paletteId) != null
          ? paletteId
          : AppThemePalettes.guildOriginal.id;

      final styleId = raw['style'];
      if (styleId is String) {
        _style = AppUiStyle.byId(styleId);
      } else {
        final legacyTextureId = raw['legacyTexture'];
        _style = legacyTextureId is String
            ? AppUiStyle.fromLegacyTextureId(legacyTextureId)
            : AppUiStyle.classic;
      }

      _appearanceMode = AppAppearanceMode.byId(
        raw['appearanceMode'] is String
            ? raw['appearanceMode'] as String
            : null,
      );
      _imageBackgroundMode = AppImageBackgroundMode.byId(
        raw['imageBackgroundMode'] is String
            ? raw['imageBackgroundMode'] as String
            : null,
      );
      _imageFitMode = AppImageFitMode.byId(
        raw['imageFitMode'] is String ? raw['imageFitMode'] as String : null,
      );
      final imageBase64 = raw['imageBackgroundBase64'];
      _imageBackgroundBase64 =
          imageBase64 is String && imageBase64.isNotEmpty ? imageBase64 : null;
      final imageName = raw['imageBackgroundName'];
      _imageBackgroundName =
          imageName is String && imageName.isNotEmpty ? imageName : null;
      _imageThemeAccountId = raw['imageThemeAccountId'] as String?;
      _workspaceImageThemeKnown = raw['workspaceImageThemeKnown'] == true;
      _workspaceBackground = ThemeBackgroundAsset.fromJson(
        raw['workspaceBackground'],
      );
      // Account assets are read from the account's shared store on login.
      if (_imageThemeAccountId != null) _imageBackgroundBase64 = null;
      final imageFont = raw['imageFontColorValue'];
      _imageFontColorValue =
          imageFont is int ? imageFont : defaultImageFontColorValue;
    } catch (_) {
      _mode = ThemeMode.system;
      _paletteId = AppThemePalettes.guildOriginal.id;
      _style = AppUiStyle.classic;
      _appearanceMode = AppAppearanceMode.color;
      _imageBackgroundMode = AppImageBackgroundMode.glass;
      _imageFitMode = AppImageFitMode.fit;
      _imageBackgroundBase64 = null;
      _imageBackgroundName = null;
      _imageFontColorValue = defaultImageFontColorValue;
      _imageThemeAccountId = null;
      _workspaceImageThemeKnown = false;
      _workspaceBackground = null;
      _customPalettes.clear();
    }
    notifyListeners();
  }

  /// Resets the selected appearance only. User-created palettes are data and
  /// must survive a reset, matching the long-standing native behavior.
  Future<void> resetToDefaults() async {
    final changed = _mode != ThemeMode.system ||
        _paletteId != AppThemePalettes.guildOriginal.id ||
        _style != AppUiStyle.classic ||
        _appearanceMode != AppAppearanceMode.color;
    _mode = ThemeMode.system;
    _paletteId = AppThemePalettes.guildOriginal.id;
    _style = AppUiStyle.classic;
    _appearanceMode = AppAppearanceMode.color;
    if (changed) notifyListeners();
    await persistTheme(_snapshot());
  }

  Future<void> setMode(ThemeMode mode) async {
    if (_mode == mode) return;
    _mode = mode;
    notifyListeners();
    await persistTheme(_snapshot());
  }

  Future<void> setPaletteId(String paletteId) async {
    final resolved = _paletteById(paletteId) ?? AppThemePalettes.guildOriginal;
    if (_paletteId == resolved.id) return;
    _paletteId = resolved.id;
    notifyListeners();
    await persistTheme(_snapshot());
  }

  Future<void> setStyle(AppUiStyle style) async {
    if (_style == style) return;
    _style = style;
    notifyListeners();
    await persistTheme(_snapshot());
  }

  Future<void> setAppearanceMode(AppAppearanceMode mode) async {
    if (_appearanceMode == mode) return;
    _appearanceMode = mode;
    _workspaceImageThemeKnown = true;
    notifyListeners();
    await persistTheme(_snapshot());
  }

  Future<void> setImageBackgroundMode(AppImageBackgroundMode mode) async {
    if (_imageBackgroundMode == mode) return;
    _imageBackgroundMode = mode;
    _workspaceImageThemeKnown = true;
    notifyListeners();
    await persistTheme(_snapshot());
  }

  Future<void> setImageFitMode(AppImageFitMode mode) async {
    if (_imageFitMode == mode) return;
    _imageFitMode = mode;
    _workspaceImageThemeKnown = true;
    notifyListeners();
    await persistTheme(_snapshot());
  }

  Future<void> setImageFontColorValue(int value) async {
    if (_imageFontColorValue == value) return;
    _imageFontColorValue = value;
    _workspaceImageThemeKnown = true;
    notifyListeners();
    await persistTheme(_snapshot());
  }

  Future<void> setImageBackground({
    required String base64,
    required String name,
  }) async {
    final normalized = base64.trim();
    if (normalized.isEmpty) {
      throw const FormatException('图片主题背景不能为空。');
    }
    final resolvedName = name.trim().isEmpty ? '背景图' : name.trim();
    final accountId = _imageThemeAccountId;
    if (accountId != null) {
      if (_workspaceBackground != null &&
          _imageBackgroundBase64 == normalized &&
          _imageBackgroundName == resolvedName) {
        return;
      }
      final bytes = base64Decode(normalized);
      if (bytes.isEmpty) throw const FormatException('图片主题背景不能为空。');
      final path = 'assets/theme-backgrounds/'
          '${DateTime.now().microsecondsSinceEpoch}-'
          '${Random.secure().nextInt(0x7fffffff).toRadixString(36)}.img';
      await _backgroundAssets.writeAssetBytes(
        accountId: accountId, relativePath: path, bytes: bytes,
      );
      if (_imageThemeAccountId != accountId) return;
      _workspaceBackground = ThemeBackgroundAsset(
        path: path, name: resolvedName, sizeBytes: bytes.length,
      );
    }
    _workspaceImageThemeKnown = true;
    _imageBackgroundBase64 = normalized;
    _imageBackgroundName = resolvedName;
    notifyListeners();
    await persistTheme(_snapshot());
  }

  Future<void> clearImageBackground() async {
    if (_imageBackgroundBase64 == null && _workspaceBackground == null) return;
    _workspaceImageThemeKnown = true;
    _workspaceBackground = null;
    _imageBackgroundBase64 = null;
    _imageBackgroundName = null;
    notifyListeners();
    await persistTheme(_snapshot());
  }

  /// Bind the shared background to the active account before restoring its
  /// workspace. A legacy locally chosen image is adopted once on upgrade.
  Future<void> bindWorkspaceImageTheme(
    String accountId, {required bool migrateLegacy}
  ) async {
    if (_imageThemeAccountId == accountId) {
      await refreshWorkspaceImageTheme();
      return;
    }
    final legacy = _imageThemeAccountId == null &&
        migrateLegacy && hasImageBackground;
    _imageThemeAccountId = accountId;
    _workspaceBackground = null;
    if (legacy) {
      await setImageBackground(
        base64: _imageBackgroundBase64!, name: _imageBackgroundName ?? '背景图',
      );
      return;
    }
    _workspaceImageThemeKnown = false;
    _appearanceMode = AppAppearanceMode.color;
    _imageBackgroundMode = AppImageBackgroundMode.glass;
    _imageFitMode = AppImageFitMode.fit;
    _imageFontColorValue = defaultImageFontColorValue;
    _imageBackgroundBase64 = null;
    _imageBackgroundName = null;
    notifyListeners();
    await persistTheme(_snapshot());
  }

  Future<void> applyWorkspaceImageTheme(Object? raw) async {
    if (raw is! Map ||
        raw['appearanceMode'] is! String ||
        raw['imageBackgroundMode'] is! String ||
        raw['imageFitMode'] is! String ||
        raw['imageFontColorValue'] is! int) {
      throw const FormatException('同步背景设置格式无效。');
    }
    final asset = ThemeBackgroundAsset.fromJson(raw['asset']);
    final sameAsset = asset?.path == _workspaceBackground?.path;
    final appearance = AppAppearanceMode.byId(raw['appearanceMode'] as String);
    final mode = AppImageBackgroundMode.byId(raw['imageBackgroundMode'] as String);
    final fit = AppImageFitMode.byId(raw['imageFitMode'] as String);
    final font = raw['imageFontColorValue'] as int;
    if (_workspaceImageThemeKnown && sameAsset &&
        asset?.name == _workspaceBackground?.name &&
        asset?.sizeBytes == _workspaceBackground?.sizeBytes &&
        appearance == _appearanceMode && mode == _imageBackgroundMode &&
        fit == _imageFitMode && font == _imageFontColorValue) {
      await refreshWorkspaceImageTheme();
      return;
    }
    _workspaceImageThemeKnown = true;
    _appearanceMode = appearance;
    _imageBackgroundMode = mode;
    _imageFitMode = fit;
    _imageFontColorValue = font;
    _workspaceBackground = asset;
    if (!sameAsset || asset == null) _imageBackgroundBase64 = null;
    _imageBackgroundName = asset?.name;
    notifyListeners();
    await persistTheme(_snapshot());
    await refreshWorkspaceImageTheme();
  }

  /// The metadata can arrive before the actual image. Keep that metadata
  /// authoritative and load the image when the existing asset sync delivers it.
  Future<void> refreshWorkspaceImageTheme() {
    final accountId = _imageThemeAccountId;
    final asset = _workspaceBackground;
    if (accountId == null || asset == null || hasImageBackground) {
      return Future<void>.value();
    }
    final pending = _backgroundRead;
    if (pending != null &&
        pending.accountId == accountId && pending.path == asset.path) {
      return pending.future;
    }
    final future = _loadWorkspaceBackground(accountId, asset);
    _backgroundRead = (accountId: accountId, path: asset.path, future: future);
    return future.whenComplete(() {
      if (identical(_backgroundRead?.future, future)) _backgroundRead = null;
    });
  }

  Future<void> _loadWorkspaceBackground(
    String accountId, ThemeBackgroundAsset asset,
  ) async {
    final bytes = await _backgroundAssets.readAssetBytes(
      accountId: accountId, relativePath: asset.path,
    );
    if (bytes == null) return;
    await acceptWorkspaceBackgroundBytes(accountId, asset.path, bytes);
  }

  /// Used by both the local asset reader and the existing relay asset writer.
  Future<void> acceptWorkspaceBackgroundBytes(
    String accountId, String path, Uint8List bytes,
  ) async {
    final asset = _workspaceBackground;
    if (_imageThemeAccountId != accountId || asset == null ||
        asset.path != path || bytes.length != asset.sizeBytes ||
        hasImageBackground) {
      return;
    }
    _imageBackgroundBase64 = base64Encode(bytes);
    notifyListeners();
    await persistTheme(_snapshot());
  }

  Future<AppThemePalette> saveCustomPalette({
    String? id,
    required String name,
    required Color seed,
    required AppThemeSemanticColors light,
    required AppThemeSemanticColors dark,
    required bool advanced,
    bool select = true,
  }) async {
    final resolvedId = id != null && id.startsWith('custom:')
        ? id
        : 'custom:${DateTime.now().microsecondsSinceEpoch}';
    final palette = AppThemePalette.custom(
      id: resolvedId,
      name: name,
      seed: seed,
      light: light,
      dark: dark,
      advanced: advanced,
    );

    final index = _customPalettes.indexWhere((item) => item.id == resolvedId);
    if (index >= 0) {
      _customPalettes[index] = palette;
    } else {
      _customPalettes.add(palette);
    }
    if (select) _paletteId = palette.id;
    notifyListeners();
    await persistTheme(_snapshot());
    return palette;
  }

  Future<void> replaceCustomPalettesFromJson(Object? raw) async {
    if (raw is! List) {
      throw const FormatException('自定义主题色设置格式无效。');
    }

    final next = <AppThemePalette>[];
    final ids = <String>{};
    for (final item in raw) {
      final palette = AppThemePalette.fromCustomJson(item);
      if (palette == null) {
        throw const FormatException('自定义主题色内容不完整或已经损坏。');
      }
      if (!ids.add(palette.id)) {
        throw FormatException('自定义主题色包含重复 ID：${palette.id}');
      }
      next.add(palette);
    }

    _customPalettes
      ..clear()
      ..addAll(next);
    if (_paletteId.startsWith('custom:') && _paletteById(_paletteId) == null) {
      _paletteId = AppThemePalettes.guildOriginal.id;
    }
    notifyListeners();
    await persistTheme(_snapshot());
  }

  Future<void> deleteCustomPalette(String id) async {
    final before = _customPalettes.length;
    _customPalettes.removeWhere((item) => item.id == id);
    if (_customPalettes.length == before) return;
    if (_paletteId == id) {
      _paletteId = AppThemePalettes.guildOriginal.id;
    }
    notifyListeners();
    await persistTheme(_snapshot());
  }

  Map<String, dynamic> _snapshot() => <String, dynamic>{
        'mode': _mode.name,
        'paletteId': _paletteId,
        'style': _style.id,
        'customPalettes': exportCustomPalettes(),
        'appearanceMode': _appearanceMode.id,
        'imageBackgroundMode': _imageBackgroundMode.id,
        'imageFitMode': _imageFitMode.id,
        // Only the pre-upgrade local image needs this legacy cache. Account
        // images already have a durable file in the existing asset store.
        if (_imageThemeAccountId == null && _imageBackgroundBase64 != null)
          'imageBackgroundBase64': _imageBackgroundBase64,
        if (_imageBackgroundName != null)
          'imageBackgroundName': _imageBackgroundName,
        'imageFontColorValue': _imageFontColorValue,
        'imageThemeAccountId': _imageThemeAccountId,
        'workspaceImageThemeKnown': _workspaceImageThemeKnown,
        'workspaceBackground': _workspaceBackground?.toJson(),
      };

  Future<Map<String, dynamic>?> readPersistedTheme();

  Future<void> persistTheme(Map<String, dynamic> value);
}
