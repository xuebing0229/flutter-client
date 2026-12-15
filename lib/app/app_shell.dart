import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/theme/app_theme_background.dart';
import '../core/theme/app_theme_store.dart';
import '../core/theme/guild_edition.dart';
import 'app_theme.dart';

class GuildMaterialApp extends StatefulWidget {
  const GuildMaterialApp({
    required this.themeStore,
    required this.home,
    this.navigatorKey,
    this.abstractMode = false,
    super.key,
  });

  final AppThemeStore themeStore;
  final bool abstractMode;
  final Widget home;
  final GlobalKey<NavigatorState>? navigatorKey;

  @override
  State<GuildMaterialApp> createState() => _GuildMaterialAppState();
}

class _GuildMaterialAppState extends State<GuildMaterialApp> {
  // MemoryImage uses byte identity as its image-cache key. Keep only the
  // active crop while rebuilding the app or switching to a masthead.
  String? _source;
  MemoryImage? _image;

  MemoryImage? _background(String? source) {
    if (_source == source) return _image;
    _source = source;
    try {
      _image = source == null || source.isEmpty
          ? null
          : MemoryImage(base64Decode(source));
    } on FormatException {
      _image = null;
    }
    return _image;
  }

  @override
  Widget build(BuildContext context) {
    final themeStore = widget.themeStore;
    final target = AppBackgroundTarget.forWindow(MediaQuery.maybeSizeOf(context));
    final image = _background(themeStore.appearanceMode == AppAppearanceMode.image
        ? themeStore.imageBackgroundFor(target)
        : null);
    final edition = widget.abstractMode ? themeStore.edition : null;
    final special = edition?.theme();
    final imageSystemUiActive = image != null && edition == null;
    // Android's default stretching overscroll can temporarily suppress a
    // BackdropFilter while a list is pulled past its edge (Flutter #138940).
    // MaterialScrollBehavior also uses it in Android browsers. Apply the
    // same existing image-glass-only workaround to native and web. Normal
    // scrolling and every other appearance mode remain unchanged.
    final disableImageGlassStretch =
        imageSystemUiActive &&
        themeStore.imageBackgroundMode == AppImageBackgroundMode.glass &&
        defaultTargetPlatform == TargetPlatform.android;

    final artwork = edition == null || image == null
        ? null
        : Image(
            image: image,
            fit: BoxFit.cover,
            excludeFromSemantics: true,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          );
    final app = _ImageThemeSystemUiScope(
      active: imageSystemUiActive,
      child: MaterialApp(
        navigatorKey: widget.navigatorKey,
        title: '冒险者公会',
        debugShowCheckedModeBanner: false,
        scrollBehavior: disableImageGlassStretch
            ? const MaterialScrollBehavior().copyWith(overscroll: false)
            : null,
        locale: const Locale('zh', 'CN'),
        supportedLocales: const <Locale>[
          Locale('zh', 'CN'),
        ],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        themeMode: special == null ? themeStore.mode : ThemeMode.light,
        theme: special ?? GuildAppTheme.light(themeStore, imageActive: imageSystemUiActive),
        darkTheme: special ?? GuildAppTheme.dark(themeStore, imageActive: imageSystemUiActive),
        builder: (context, child) {
          if (!imageSystemUiActive) {
            // Preserve the original color-theme behavior. In particular, do
            // not install any system-bar overlay style when image mode is off.
            return child ?? const SizedBox.shrink();
          }

          final content = Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                child: ColoredBox(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xFF121212)
                      : const Color(0xFFF4F4F4),
                  child: Image(
                    image: image,
                    fit: switch (themeStore.imageFitMode) {
                      AppImageFitMode.fit => BoxFit.contain,
                      AppImageFitMode.fill => BoxFit.cover,
                    },
                    excludeFromSemantics: true,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              ),
              child ?? const SizedBox.shrink(),
            ],
          );

          final font = themeStore.imageFontColor;
          final iconBrightness = font.computeLuminance() > 0.55
              ? Brightness.light
              : Brightness.dark;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness: iconBrightness,
              systemStatusBarContrastEnforced: false,
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarDividerColor: Colors.transparent,
              systemNavigationBarIconBrightness: iconBrightness,
              systemNavigationBarContrastEnforced: false,
            ),
            child: content,
          );
        },
        home: widget.home,
      ),
    );
    return GuildEditionScope(edition: edition, artwork: artwork, child: app);
  }
}

class _ImageThemeSystemUiScope extends StatefulWidget {
  const _ImageThemeSystemUiScope({
    required this.active,
    required this.child,
  });

  final bool active;
  final Widget child;

  @override
  State<_ImageThemeSystemUiScope> createState() =>
      _ImageThemeSystemUiScopeState();
}

class _ImageThemeSystemUiScopeState extends State<_ImageThemeSystemUiScope> {
  static const MethodChannel _channel =
      MethodChannel('app.image_theme_system_ui');

  var _enteredImageMode = false;

  bool get _supportsNativeBridge =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    if (widget.active) {
      _enterImageMode();
    }
  }

  @override
  void didUpdateWidget(covariant _ImageThemeSystemUiScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    if (widget.active) {
      _enterImageMode();
    } else {
      _exitImageMode();
    }
  }

  @override
  void dispose() {
    if (_enteredImageMode) {
      _exitImageMode();
    }
    super.dispose();
  }

  void _enterImageMode() {
    if (!_supportsNativeBridge || _enteredImageMode) return;
    _enteredImageMode = true;
    unawaited(_invokeNative('enterImageTheme'));
  }

  void _exitImageMode() {
    if (!_supportsNativeBridge || !_enteredImageMode) return;
    _enteredImageMode = false;
    unawaited(_invokeNative('exitImageTheme'));
  }

  Future<void> _invokeNative(String method) async {
    try {
      await _channel.invokeMethod<void>(method);
    } catch (_) {
      // System-bar styling must never block the app or theme switching.
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
