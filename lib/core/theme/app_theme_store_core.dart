import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../features/orders/data/order_reference_image_store.dart';

import 'app_theme_background.dart';
import '../portability/workspace_image_asset.dart';
import 'app_theme_palette.dart';
import 'app_ui_style.dart';

typedef _BackgroundSlot = ({
  String? base64,
  String? name,
  WorkspaceImageAsset? asset,
});

abstract class AppThemeStoreCore extends ChangeNotifier {
  AppThemeStoreCore({OrderReferenceImageStore? backgroundAssets})
      : _backgroundAssets = backgroundAssets ?? OrderReferenceImageStore();

  static const int defaultImageFontColorValue = 0xFFFFFFFF;

  ThemeMode _mode = ThemeMode.system;
  String _paletteId = AppThemePalettes.guildOriginal.id;
  AppUiStyle _style = AppUiStyle.classic;
  AppAppearanceMode _appearanceMode = AppAppearanceMode.color;
  AppImageBackgroundMode _imageBackgroundMode = AppImageBackgroundMode.glass;
  AppImageFitMode _imageFitMode = AppImageFitMode.fill;
  double _imageBackgroundOpacity = 1.0;
  bool _imageBackgroundDarkBase = true;
  String? _imageBackgroundBase64;
  String? _imageBackgroundName;
  int _imageFontColorValue = defaultImageFontColorValue;
  String? _imageThemeAccountId;
  WorkspaceImageAsset? _workspaceBackground;
  bool _workspaceImageThemeKnown = false;
  final _scopedBackgrounds = <AppBackgroundTarget, _BackgroundSlot>{};
  final _backgroundReads = <(String, String), Future<void>>{};
  final OrderReferenceImageStore _backgroundAssets;
  final List<AppThemePalette> _customPalettes = <AppThemePalette>[];

  ThemeMode get mode => _mode;
  String get paletteId => _paletteId;
  AppUiStyle get style => _style;
  AppAppearanceMode get appearanceMode => _appearanceMode;
  AppImageBackgroundMode get imageBackgroundMode => _imageBackgroundMode;
  AppImageFitMode get imageFitMode => _imageFitMode;
  double get imageBackgroundOpacity => _imageBackgroundOpacity;
  bool get imageBackgroundDarkBase => _imageBackgroundDarkBase;
  Color get imageBackgroundBaseColor =>
      _imageBackgroundDarkBase ? Colors.black : Colors.white;
  _BackgroundSlot _backgroundFor(AppBackgroundTarget target) =>
      _scopedBackgrounds[target] ?? (
        base64: _imageBackgroundBase64,
        name: _imageBackgroundName,
        asset: _workspaceBackground,
      );

  String? imageBackgroundFor(AppBackgroundTarget target) =>
      _backgroundFor(target).base64;
  String? imageBackgroundNameFor(AppBackgroundTarget target) =>
      _backgroundFor(target).name;

  String? get imageBackgroundBase64 =>
      imageBackgroundFor(AppBackgroundTarget.forWindow());
  String? get imageBackgroundName =>
      imageBackgroundNameFor(AppBackgroundTarget.forWindow());
  int get imageFontColorValue => _imageFontColorValue;
  Color get imageFontColor => Color(_imageFontColorValue);
  String? get workspaceBackgroundPath =>
      _backgroundFor(AppBackgroundTarget.forWindow()).asset?.path;

  Set<String> get workspaceBackgroundPaths => {
    if (_workspaceBackground case final asset?) asset.path,
    for (final slot in _scopedBackgrounds.values)
      if (slot.asset case final asset?) asset.path,
  };

  bool workspaceBackgroundAvailable(String path) =>
      (_workspaceBackground?.path == path && _imageBackgroundBase64 != null) ||
      _scopedBackgrounds.values.any(
        (slot) => slot.asset?.path == path && slot.base64 != null,
      );

  bool get hasPendingWorkspaceBackgrounds =>
      (_workspaceBackground != null && _imageBackgroundBase64 == null) ||
      _scopedBackgrounds.values.any(
        (slot) => slot.asset != null && slot.base64 == null,
      );

  bool get hasAnyImageBackground =>
      _imageBackgroundBase64 != null || _workspaceBackground != null ||
      _scopedBackgrounds.values.any(
        (slot) => slot.base64 != null || slot.asset != null,
      );

  Map<String, dynamic> get workspaceScopedBackgrounds => {
    for (final entry in _scopedBackgrounds.entries)
      entry.key.syncKey: {'asset': entry.value.asset?.toJson()},
  };

  Map<String, dynamic>? get workspaceImageTheme => !_workspaceImageThemeKnown
      ? null
      : <String, dynamic>{
          'appearanceMode': _appearanceMode.id,
          'imageBackgroundMode': _imageBackgroundMode.id,
          'imageFitMode': _imageFitMode.id,
          'imageBackgroundOpacity': _imageBackgroundOpacity,
          'imageBackgroundDarkBase': _imageBackgroundDarkBase,
          'imageFontColorValue': _imageFontColorValue,
          'asset': _workspaceBackground?.toJson(),
        };
  bool get hasImageBackground =>
      imageBackgroundBase64?.isNotEmpty == true;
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
      _imageBackgroundOpacity = _readImageOpacity(raw['imageBackgroundOpacity']);
      final imageBase64 = raw['imageBackgroundBase64'];
      _imageBackgroundBase64 =
          imageBase64 is String && imageBase64.isNotEmpty ? imageBase64 : null;
      final imageName = raw['imageBackgroundName'];
      _imageBackgroundName =
          imageName is String && imageName.isNotEmpty ? imageName : null;
      _imageThemeAccountId = raw['imageThemeAccountId'] as String?;
      _workspaceImageThemeKnown = raw['workspaceImageThemeKnown'] == true;
      _workspaceBackground = WorkspaceImageAsset.fromJson(
        raw['workspaceBackground'], folder: 'theme-backgrounds',
      );
      // Account assets are read from the account's shared store on login.
      if (_imageThemeAccountId != null) _imageBackgroundBase64 = null;
      _scopedBackgrounds.clear();
      final scoped = raw['scopedBackgrounds'];
      if (scoped is Map) {
        for (final target in AppBackgroundTarget.values) {
          final value = scoped[target.name];
          if (value is! Map) continue;
          final asset = WorkspaceImageAsset.fromJson(
            value['asset'], folder: 'theme-backgrounds',
          );
          _scopedBackgrounds[target] = (
            asset: asset,
            name: asset?.name ?? value['name'] as String?,
            base64: _imageThemeAccountId == null ? value['base64'] as String? : null,
          );
        }
      }
      final imageFont = raw['imageFontColorValue'];
      _imageFontColorValue =
          imageFont is int ? imageFont : defaultImageFontColorValue;
      _imageBackgroundDarkBase = _readImageDarkBase(
        raw['imageBackgroundDarkBase'], _imageFontColorValue,
      );
    } catch (_) {
      _mode = ThemeMode.system;
      _paletteId = AppThemePalettes.guildOriginal.id;
      _style = AppUiStyle.classic;
      _appearanceMode = AppAppearanceMode.color;
      _imageBackgroundMode = AppImageBackgroundMode.glass;
      _imageFitMode = AppImageFitMode.fill;
      _imageBackgroundOpacity = 1.0;
      _imageBackgroundDarkBase = true;
      _imageBackgroundBase64 = null;
      _imageBackgroundName = null;
      _imageFontColorValue = defaultImageFontColorValue;
      _imageThemeAccountId = null;
      _workspaceImageThemeKnown = false;
      _workspaceBackground = null;
      _scopedBackgrounds.clear();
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

  static double _readImageOpacity(Object? value) =>
      value is num && value.isFinite
          ? value.clamp(0.0, 1.0).toDouble()
          : 1.0;

  Future<void> setImageBackgroundOpacity(double value) async {
    final opacity = _readImageOpacity(value);
    if (_imageBackgroundOpacity == opacity) return;
    _imageBackgroundOpacity = opacity;
    _workspaceImageThemeKnown = true;
    notifyListeners();
    await persistTheme(_snapshot());
  }

  // Legacy image themes selected their backing color from the font.
  // Preserve that initial choice when the independent setting is absent.
  static bool _readImageDarkBase(Object? value, int font) =>
      value is bool ? value : Color(font).computeLuminance() > 0.55;

  Future<void> setImageBackgroundDarkBase(bool value) async {
    if (_imageBackgroundDarkBase == value) return;
    _imageBackgroundDarkBase = value;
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
      final asset = await WorkspaceImageAsset.save(
        store: _backgroundAssets, accountId: accountId,
        folder: 'theme-backgrounds', base64: normalized, name: resolvedName,
      );
      if (_imageThemeAccountId != accountId) return;
      _workspaceBackground = asset;
    }
    _workspaceImageThemeKnown = true;
    _imageBackgroundBase64 = normalized;
    _imageBackgroundName = resolvedName;
    notifyListeners();
    await persistTheme(_snapshot());
  }

  /// Save every selected crop before changing the active theme. Cancelling
  /// the second crop or a failed asset write leaves both slots unchanged.
  Future<void> setImageBackgrounds(
    Map<AppBackgroundTarget, ({String base64, String name})> images,
  ) async {
    final accountId = _imageThemeAccountId;
    final next = <AppBackgroundTarget, _BackgroundSlot>{};
    for (final entry in images.entries) {
      final base64 = entry.value.base64.trim();
      if (base64.isEmpty) {
        throw const FormatException('图片主题背景不能为空。');
      }
      final name = entry.value.name.trim().isEmpty
          ? '背景图' : entry.value.name.trim();
      final asset = accountId == null ? null : await WorkspaceImageAsset.save(
        store: _backgroundAssets, accountId: accountId,
        folder: 'theme-backgrounds', base64: base64, name: name,
      );
      next[entry.key] = (base64: base64, name: name, asset: asset);
    }
    if (_imageThemeAccountId != accountId || next.isEmpty) return;
    _scopedBackgrounds.addAll(next);
    _workspaceImageThemeKnown = true;
    // Once both slots have their own image, the legacy fallback is unused.
    if (AppBackgroundTarget.values.every(_scopedBackgrounds.containsKey)) {
      _workspaceBackground = null;
      _imageBackgroundBase64 = null;
      _imageBackgroundName = null;
    }
    notifyListeners();
    await persistTheme(_snapshot());
  }

  Future<void> clearImageBackground() async {
    if (!hasAnyImageBackground) return;
    for (final target in _scopedBackgrounds.keys.toList()) {
      _scopedBackgrounds[target] = (base64: null, name: null, asset: null);
    }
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
        migrateLegacy && hasAnyImageBackground;
    final legacyBase64 = _imageBackgroundBase64;
    final legacyName = _imageBackgroundName;
    final scoped = Map<AppBackgroundTarget, _BackgroundSlot>.of(_scopedBackgrounds);
    _imageThemeAccountId = accountId;
    _workspaceBackground = null;
    _scopedBackgrounds.clear();
    if (legacy) {
      if (legacyBase64 != null) {
        await setImageBackground(
          base64: legacyBase64, name: legacyName ?? '背景图',
        );
      }
      await setImageBackgrounds({
        for (final entry in scoped.entries)
          if (entry.value.base64 != null)
            entry.key: (base64: entry.value.base64!, name: entry.value.name ?? '背景图'),
      });
      return;
    }
    _workspaceImageThemeKnown = false;
    _appearanceMode = AppAppearanceMode.color;
    _imageBackgroundMode = AppImageBackgroundMode.glass;
    _imageFitMode = AppImageFitMode.fill;
    _imageBackgroundOpacity = 1.0;
    _imageBackgroundDarkBase = true;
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
    final asset = WorkspaceImageAsset.fromJson(raw['asset'], folder: 'theme-backgrounds');
    final sameAsset = asset?.path == _workspaceBackground?.path;
    final appearance = AppAppearanceMode.byId(raw['appearanceMode'] as String);
    final mode = AppImageBackgroundMode.byId(raw['imageBackgroundMode'] as String);
    final fit = AppImageFitMode.byId(raw['imageFitMode'] as String);
    final font = raw['imageFontColorValue'] as int;
    final opacity = _readImageOpacity(raw['imageBackgroundOpacity']);
    final darkBase = _readImageDarkBase(raw['imageBackgroundDarkBase'], font);
    if (_workspaceImageThemeKnown && sameAsset &&
        asset?.name == _workspaceBackground?.name &&
        asset?.sizeBytes == _workspaceBackground?.sizeBytes &&
        appearance == _appearanceMode && mode == _imageBackgroundMode &&
        fit == _imageFitMode && font == _imageFontColorValue &&
        opacity == _imageBackgroundOpacity &&
        darkBase == _imageBackgroundDarkBase) {
      await refreshWorkspaceImageTheme();
      return;
    }
    _workspaceImageThemeKnown = true;
    _appearanceMode = appearance;
    _imageBackgroundMode = mode;
    _imageFitMode = fit;
    _imageBackgroundOpacity = opacity;
    _imageBackgroundDarkBase = darkBase;
    _imageFontColorValue = font;
    _workspaceBackground = asset;
    if (!sameAsset || asset == null) _imageBackgroundBase64 = null;
    _imageBackgroundName = asset?.name;
    notifyListeners();
    await persistTheme(_snapshot());
    await refreshWorkspaceImageTheme();
  }

  /// The two descriptors are separate sync fields. Concurrent edits to
  /// different devices therefore merge without replacing each other.
  Future<void> applyWorkspaceScopedBackgrounds(Map<String, dynamic> settings) async {
    final next = <AppBackgroundTarget, _BackgroundSlot>{};
    for (final target in AppBackgroundTarget.values) {
      final raw = settings[target.syncKey];
      if (raw == null) continue;
      if (raw is! Map || !raw.containsKey('asset')) {
        throw const FormatException('同步背景图片记录无效。');
      }
      final asset = WorkspaceImageAsset.fromJson(raw['asset'], folder: 'theme-backgrounds');
      final previous = _scopedBackgrounds[target];
      if (previous != null && asset?.path == previous.asset?.path &&
          asset?.name == previous.asset?.name &&
          asset?.sizeBytes == previous.asset?.sizeBytes) {
        next[target] = previous;
      } else {
        next[target] = (asset: asset, name: asset?.name, base64: null);
      }
    }
    final changed = next.length != _scopedBackgrounds.length ||
        next.entries.any((entry) => _scopedBackgrounds[entry.key] != entry.value);
    if (changed) {
      _scopedBackgrounds
        ..clear()
        ..addAll(next);
      notifyListeners();
      await persistTheme(_snapshot());
    }
    await refreshWorkspaceImageTheme();
  }

  /// Metadata can arrive before image bytes. Reuse the same asset store and
  /// reader for legacy and scoped backgrounds, including identical images.
  Future<void> refreshWorkspaceImageTheme() async {
    final accountId = _imageThemeAccountId;
    if (accountId == null) return;
    final assets = <String, WorkspaceImageAsset>{
      if (_workspaceBackground != null && _imageBackgroundBase64 == null)
        _workspaceBackground!.path: _workspaceBackground!,
      for (final slot in _scopedBackgrounds.values)
        if (slot.asset != null && slot.base64 == null)
          slot.asset!.path: slot.asset!,
    };
    await Future.wait(assets.values.map((asset) {
      final key = (accountId, asset.path);
      return _backgroundReads.putIfAbsent(key, () async {
        try {
          final bytes = await _backgroundAssets.readAssetBytes(
            accountId: accountId, relativePath: asset.path,
          );
          if (bytes != null) {
            await acceptWorkspaceBackgroundBytes(accountId, asset.path, bytes);
          }
        } finally {
          _backgroundReads.remove(key);
        }
      });
    }));
  }

  Future<void> acceptWorkspaceBackgroundBytes(
    String accountId, String path, Uint8List bytes,
  ) async {
    if (_imageThemeAccountId != accountId) return;
    bool matches(WorkspaceImageAsset? asset) =>
        asset?.path == path && asset?.sizeBytes == bytes.length;
    String? encoded;
    if (_imageBackgroundBase64 == null && matches(_workspaceBackground)) {
      _imageBackgroundBase64 = encoded = base64Encode(bytes);
    }
    for (final entry in _scopedBackgrounds.entries.toList()) {
      final slot = entry.value;
      if (slot.base64 == null && matches(slot.asset)) {
        _scopedBackgrounds[entry.key] = (
          asset: slot.asset, name: slot.name,
          base64: encoded ??= base64Encode(bytes),
        );
      }
    }
    if (encoded == null) return;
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
        'imageBackgroundOpacity': _imageBackgroundOpacity,
        'imageBackgroundDarkBase': _imageBackgroundDarkBase,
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
        'scopedBackgrounds': {
          for (final entry in _scopedBackgrounds.entries)
            entry.key.name: {
              'asset': entry.value.asset?.toJson(),
              'name': entry.value.name,
              if (_imageThemeAccountId == null && entry.value.base64 != null)
                'base64': entry.value.base64,
            },
        },
      };

  Future<Map<String, dynamic>?> readPersistedTheme();

  Future<void> persistTheme(Map<String, dynamic> value);
}
