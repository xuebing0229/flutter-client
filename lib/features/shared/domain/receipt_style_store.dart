import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/portability/workspace_image_asset.dart';
import '../../orders/data/order_reference_image_store.dart';

bool receiptStyleHasInlineImages(Object? raw) {
  if (raw is! Map) return false;
  final presets = raw['presets'];
  return raw['backgroundImageBase64'] != null ||
      (presets is List && presets.any((p) => p is Map && p['backgroundImageBase64'] != null));
}

class ReceiptStylePreset {
  const ReceiptStylePreset({
    required this.id,
    required this.name,
    required this.fontColorValue,
    this.headerText,
    this.backgroundImageBase64,
    this.backgroundImageName,
    this.backgroundAsset,
  });

  final String id;
  final String name;
  final int fontColorValue;
  final String? headerText;
  final String? backgroundImageBase64;
  final String? backgroundImageName;
  final WorkspaceImageAsset? backgroundAsset;

  bool get backgroundPending => backgroundAsset != null && backgroundImageBase64 == null;

  Map<String, dynamic> toJson({bool workspace = false}) => <String, dynamic>{
        'id': id,
        'name': name,
        'fontColorValue': fontColorValue,
        if (headerText != null) 'headerText': headerText,
        if (workspace && backgroundAsset != null)
          'backgroundAsset': backgroundAsset!.toJson()
        else if (backgroundImageBase64 != null)
          'backgroundImageBase64': backgroundImageBase64,
        if (backgroundImageName != null)
          'backgroundImageName': backgroundImageName,
      };

  factory ReceiptStylePreset.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final font = json['fontColorValue'];
    final headerText = json['headerText'];
    final background = json['backgroundImageBase64'];
    final backgroundName = json['backgroundImageName'];

    if (id is! String || id.trim().isEmpty) {
      throw const FormatException('小票样式预设 ID 无效。');
    }
    if (name is! String || name.trim().isEmpty) {
      throw const FormatException('小票样式预设名称无效。');
    }
    if (font is! int) {
      throw const FormatException('小票样式预设字体颜色无效。');
    }
    if (headerText != null && headerText is! String) {
      throw const FormatException('小票样式预设抬头文字无效。');
    }
    if (background != null && background is! String) {
      throw const FormatException('小票样式预设背景无效。');
    }
    if (backgroundName != null && backgroundName is! String) {
      throw const FormatException('小票样式预设背景名称无效。');
    }

    return ReceiptStylePreset(
      id: id,
      name: name.trim(),
      fontColorValue: font,
      headerText: headerText as String?,
      backgroundImageBase64: background as String?,
      backgroundImageName: backgroundName as String?,
      backgroundAsset: WorkspaceImageAsset.fromJson(
        json['backgroundAsset'], folder: 'receipt-backgrounds',
      ),
    );
  }
}

class ReceiptStyleStore extends ChangeNotifier {
  ReceiptStyleStore({String? accountId, OrderReferenceImageStore? assets})
      : _accountId = accountId, _assets = assets ?? OrderReferenceImageStore();

  static const int defaultFontColorValue = 0xFF000000;
  final String? _accountId;
  final OrderReferenceImageStore _assets;
  WorkspaceImageAsset? _backgroundAsset;

  int _fontColorValue = defaultFontColorValue;
  String? _headerText;
  String? _backgroundImageBase64;
  String? _backgroundImageName;
  final List<ReceiptStylePreset> _presets = <ReceiptStylePreset>[];

  int get fontColorValue => _fontColorValue;
  String? get headerText => _headerText;
  String? get backgroundImageBase64 => _backgroundImageBase64;
  String? get backgroundImageName => _backgroundImageName;
  bool get backgroundPending => _backgroundAsset != null && _backgroundImageBase64 == null;
  Iterable<String> get workspaceAssetPaths => {
    if (_backgroundAsset != null) _backgroundAsset!.path,
    for (final preset in _presets)
      if (preset.backgroundAsset != null) preset.backgroundAsset!.path,
  };
  /// Loaded originals needed when an old backup is migrated into staging.
  Map<String, String> get loadedWorkspaceImages => {
    for (final path in workspaceAssetPaths)
      if (_cachedBytes(path) case final String bytes) path: bytes,
  };

  bool get hasPendingWorkspaceImages =>
      backgroundPending || _presets.any((preset) => preset.backgroundPending);

  Future<WorkspaceImageAsset?> _saveBackground(String? base64, String? name) async {
    final accountId = _accountId;
    if (accountId == null || base64 == null || base64.isEmpty) return null;
    final existing = [
      if (_backgroundAsset != null && _backgroundImageBase64 == base64) _backgroundAsset!,
      for (final preset in _presets)
        if (preset.backgroundAsset != null && preset.backgroundImageBase64 == base64)
          preset.backgroundAsset!,
    ].firstOrNull;
    if (existing != null) {
      return WorkspaceImageAsset(path: existing.path, name: name ?? '背景图', sizeBytes: existing.sizeBytes);
    }
    return WorkspaceImageAsset.save(
      store: _assets, accountId: accountId, folder: 'receipt-backgrounds',
      base64: base64, name: name ?? '背景图',
    );
  }

  String? _cachedBytes(String path) {
    if (_backgroundAsset?.path == path && _backgroundImageBase64 != null) {
      return _backgroundImageBase64;
    }
    for (final preset in _presets) {
      if (preset.backgroundAsset?.path == path && preset.backgroundImageBase64 != null) {
        return preset.backgroundImageBase64;
      }
    }
    return null;
  }

  Future<({WorkspaceImageAsset? asset, String? base64})> _resolveBackground(
    WorkspaceImageAsset? asset, String? base64, String? name,
  ) async {
    if (asset == null && base64 != null && _accountId != null) {
      asset = await _saveBackground(base64, name);
    }
    if (asset != null && base64 == null && _accountId != null) {
      base64 = _cachedBytes(asset.path) ?? await asset.readBase64(_assets, _accountId);
    }
    return (asset: asset, base64: base64);
  }

  Future<void> refreshWorkspaceImages() async {
    if (_accountId == null || !hasPendingWorkspaceImages) return;
    final paths = <String>{
      if (backgroundPending) _backgroundAsset!.path,
      for (final preset in _presets)
        if (preset.backgroundPending) preset.backgroundAsset!.path,
    };
    for (final path in paths) {
      final cached = _cachedBytes(path);
      final bytes = cached == null
          ? await _assets.readAssetBytes(accountId: _accountId, relativePath: path)
          : base64Decode(cached);
      if (bytes != null) acceptWorkspaceImageBytes(path, bytes);
    }
  }

  bool workspaceImageAvailable(String path) =>
      _cachedBytes(path) != null;

  void acceptWorkspaceImageBytes(String path, Uint8List bytes) {
    String? encoded;
    var changed = false;
    if (backgroundPending && _backgroundAsset!.path == path &&
        _backgroundAsset!.sizeBytes == bytes.length) {
      _backgroundImageBase64 = encoded ??= base64Encode(bytes);
      changed = true;
    }
    for (var i = 0; i < _presets.length; i++) {
      final preset = _presets[i];
      if (preset.backgroundPending && preset.backgroundAsset!.path == path &&
          preset.backgroundAsset!.sizeBytes == bytes.length) {
        _presets[i] = ReceiptStylePreset.fromJson({
          ...preset.toJson(workspace: true), 'backgroundImageBase64': encoded ??= base64Encode(bytes),
        });
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }
  List<ReceiptStylePreset> get presets =>
      List<ReceiptStylePreset>.unmodifiable(_presets);

  String effectiveHeaderText(String defaultHeaderText) =>
      _headerText ?? defaultHeaderText.trim();

  bool get isDefault =>
      _fontColorValue == defaultFontColorValue &&
      _headerText == null &&
      _backgroundImageBase64 == null && _backgroundAsset == null;

  void setFontColorValue(int value) {
    if (_fontColorValue == value) return;
    _fontColorValue = value;
    notifyListeners();
  }

  /// null follows the account username; an empty string intentionally hides it.
  void setHeaderText(String? value) {
    if (_headerText == value) return;
    _headerText = value;
    notifyListeners();
  }

  Future<void> setBackgroundImage({
    required String base64,
    required String name,
  }) async {
    _backgroundAsset = await _saveBackground(base64, name);
    _backgroundImageBase64 = base64;
    _backgroundImageName = name;
    notifyListeners();
  }

  void clearBackgroundImage() {
    if (_backgroundImageBase64 == null && _backgroundImageName == null && _backgroundAsset == null) return;
    _backgroundAsset = null;
    _backgroundImageBase64 = null;
    _backgroundImageName = null;
    notifyListeners();
  }

  void resetDefault() {
    final changed = !isDefault || _backgroundImageName != null;
    _fontColorValue = defaultFontColorValue;
    _headerText = null;
    _backgroundAsset = null;
    _backgroundImageBase64 = null;
    _backgroundImageName = null;
    if (changed) notifyListeners();
  }

  ReceiptStylePreset saveCurrentPreset(
    String name, {
    required String resolvedHeaderText,
  }) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('小票样式预设名称不能为空。');
    }
    final preset = ReceiptStylePreset(
      id: 'receipt-style-${DateTime.now().microsecondsSinceEpoch}',
      name: trimmed,
      fontColorValue: _fontColorValue,
      headerText: resolvedHeaderText,
      backgroundImageBase64: _backgroundImageBase64,
      backgroundImageName: _backgroundImageName,
      backgroundAsset: _backgroundAsset,
    );
    _presets.add(preset);
    notifyListeners();
    return preset;
  }

  void applyPreset(String id) {
    final preset = _presets.where((item) => item.id == id).firstOrNull;
    if (preset == null) return;
    _fontColorValue = preset.fontColorValue;
    if (preset.headerText != null) {
      _headerText = preset.headerText;
    }
    _backgroundAsset = preset.backgroundAsset;
    _backgroundImageBase64 = preset.backgroundImageBase64;
    _backgroundImageName = preset.backgroundImageName;
    notifyListeners();
  }

  void deletePreset(String id) {
    final before = _presets.length;
    _presets.removeWhere((item) => item.id == id);
    if (_presets.length != before) notifyListeners();
  }

  Future<ReceiptStylePreset> importPreset(
    ReceiptStylePreset source, {
    bool apply = true,
  }) async {
    if (source.backgroundPending) throw const FormatException('分享图片缺少小票背景原图。');
    final asset = await _saveBackground(source.backgroundImageBase64, source.backgroundImageName);
    final imported = ReceiptStylePreset(
      id: 'receipt-style-${DateTime.now().microsecondsSinceEpoch}',
      name: source.name,
      fontColorValue: source.fontColorValue,
      headerText: source.headerText,
      backgroundImageBase64: source.backgroundImageBase64,
      backgroundImageName: source.backgroundImageName,
      backgroundAsset: asset,
    );
    _presets.add(imported);
    if (apply) {
      _fontColorValue = imported.fontColorValue;
      if (imported.headerText != null) {
        _headerText = imported.headerText;
      }
      _backgroundAsset = imported.backgroundAsset;
      _backgroundImageBase64 = imported.backgroundImageBase64;
      _backgroundImageName = imported.backgroundImageName;
    }
    notifyListeners();
    return imported;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'fontColorValue': _fontColorValue,
        if (_headerText != null) 'headerText': _headerText,
        if (_backgroundAsset != null)
          'backgroundAsset': _backgroundAsset!.toJson()
        else if (_backgroundImageBase64 != null)
          'backgroundImageBase64': _backgroundImageBase64,
        if (_backgroundImageName != null)
          'backgroundImageName': _backgroundImageName,
        'presets': <Map<String, dynamic>>[
          for (final preset in _presets) preset.toJson(workspace: true),
        ],
      };

  Future<void> applyJson(Object? raw) async {
    if (raw == null) {
      _fontColorValue = defaultFontColorValue;
      _headerText = null;
      _backgroundAsset = null;
      _backgroundImageBase64 = null;
      _backgroundImageName = null;
      _presets.clear();
      notifyListeners();
      return;
    }
    if (raw is! Map) {
      throw const FormatException('同步小票样式格式无效。');
    }
    final json = raw.map((key, value) => MapEntry(key.toString(), value));
    final font = json['fontColorValue'];
    final headerText = json['headerText'];
    if (font != null && font is! int) {
      throw const FormatException('同步小票字体颜色格式无效。');
    }
    if (headerText != null && headerText is! String) {
      throw const FormatException('同步小票抬头文字格式无效。');
    }
    final background = json['backgroundImageBase64'];
    final name = json['backgroundImageName'];
    if (background != null && background is! String) {
      throw const FormatException('同步小票背景格式无效。');
    }
    if (name != null && name is! String) {
      throw const FormatException('同步小票背景名称格式无效。');
    }

    final current = await _resolveBackground(
      WorkspaceImageAsset.fromJson(json['backgroundAsset'], folder: 'receipt-backgrounds'),
      background as String?, name as String?,
    );
    final rawPresets = json['presets'];
    if (rawPresets != null && rawPresets is! List) {
      throw const FormatException('同步小票样式预设格式无效。');
    }
    final presets = <ReceiptStylePreset>[];
    if (rawPresets is List) {
      for (final item in rawPresets) {
        if (item is! Map) {
          throw const FormatException('同步小票样式预设条目无效。');
        }
        final preset = ReceiptStylePreset.fromJson(
          item.map((key, value) => MapEntry(key.toString(), value)),
        );
        final image = await _resolveBackground(
          preset.backgroundAsset, preset.backgroundImageBase64, preset.backgroundImageName,
        );
        presets.add(ReceiptStylePreset(
          id: preset.id, name: preset.name, fontColorValue: preset.fontColorValue,
          headerText: preset.headerText, backgroundImageBase64: image.base64,
          backgroundImageName: preset.backgroundImageName,
          backgroundAsset: image.asset,
        ));
      }
    }

    _fontColorValue = font is int ? font : defaultFontColorValue;
    _headerText = headerText as String?;
    _backgroundAsset = current.asset;
    _backgroundImageBase64 = current.base64;
    _backgroundImageName = name;
    _presets
      ..clear()
      ..addAll(presets);
    notifyListeners();
  }
}
