import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// The single window-sized background and its coordinate space. Floating
/// surfaces reuse this image provider and paint settings, not a screenshot
/// of the workspace. The link keeps their background stationary even while
/// a drawer or sheet is moving.
class GuildImageBackground extends StatefulWidget {
  const GuildImageBackground({
    required this.bytes,
    required this.baseColor,
    required this.opacity,
    required this.fit,
    required this.child,
    super.key,
  });

  final Uint8List bytes;
  final Color baseColor;
  final double opacity;
  final BoxFit fit;
  final Widget child;

  @override
  State<GuildImageBackground> createState() => _GuildImageBackgroundState();
}

class _GuildImageBackgroundState extends State<GuildImageBackground> {
  final _link = LayerLink();
  late MemoryImage _image = MemoryImage(widget.bytes);

  @override
  void didUpdateWidget(GuildImageBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bytes != widget.bytes) _image = MemoryImage(widget.bytes);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final backdrop = _ImageBackdropScope(
        link: _link,
        windowSize: constraints.biggest,
        image: _image,
        baseColor: widget.baseColor,
        opacity: widget.opacity,
        fit: widget.fit,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: CompositedTransformTarget(
                link: _link,
                child: RepaintBoundary(
                  child: _BackgroundImage(
                    image: _image,
                    baseColor: widget.baseColor,
                    opacity: widget.opacity,
                    fit: widget.fit,
                  ),
                ),
              ),
            ),
            Positioned.fill(child: widget.child),
          ],
        ),
      );
      return backdrop;
    },
  );
}

class _BackgroundImage extends StatelessWidget {
  const _BackgroundImage({
    required this.image,
    required this.baseColor,
    required this.opacity,
    required this.fit,
  });

  final MemoryImage image;
  final Color baseColor;
  final double opacity;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: baseColor,
    child: Image(
      image: image,
      opacity: AlwaysStoppedAnimation(opacity),
      fit: fit,
      alignment: Alignment.center,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    ),
  );
}

class _ImageBackdropScope extends InheritedWidget {
  const _ImageBackdropScope({
    required this.link,
    required this.windowSize,
    required this.image,
    required this.baseColor,
    required this.opacity,
    required this.fit,
    required super.child,
  });

  final LayerLink link;
  final Size windowSize;
  final MemoryImage image;
  final Color baseColor;
  final double opacity;
  final BoxFit fit;

  static _ImageBackdropScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ImageBackdropScope>();

  @override
  bool updateShouldNotify(_ImageBackdropScope oldWidget) =>
      link != oldWidget.link ||
      windowSize != oldWidget.windowSize ||
      image != oldWidget.image ||
      baseColor != oldWidget.baseColor ||
      opacity != oldWidget.opacity ||
      fit != oldWidget.fit;
}

/// Repaints just the original background within a floating surface, then
/// draws its own UI. In ordinary color themes it is a no-op. Clip the entire
/// surface using its existing shape; the follower is always window-aligned.
class GuildImageOverlay extends StatelessWidget {
  const GuildImageOverlay({
    required this.child,
    this.blur = 0,
    this.shape,
    this.tint,
    super.key,
  });

  final Widget child;
  final double blur;
  final ShapeBorder? shape;
  final Color? tint;

  static bool available(BuildContext context) =>
      _ImageBackdropScope.maybeOf(context) != null;

  @override
  Widget build(BuildContext context) {
    final backdrop = _ImageBackdropScope.maybeOf(context);
    if (backdrop == null) return child;
    Widget background = _BackgroundImage(
      image: backdrop.image,
      baseColor: backdrop.baseColor,
      opacity: backdrop.opacity,
      fit: backdrop.fit,
    );
    if (blur > 0) {
      background = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(
          sigmaX: blur, sigmaY: blur, tileMode: ui.TileMode.clamp,
        ),
        child: background,
      );
    }
    final surface = Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: ClipRect(
            child: IgnorePointer(
              child: CompositedTransformFollower(
                link: backdrop.link,
                showWhenUnlinked: false,
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: backdrop.windowSize.width,
                  maxWidth: backdrop.windowSize.width,
                  minHeight: backdrop.windowSize.height,
                  maxHeight: backdrop.windowSize.height,
                  child: background,
                ),
              ),
            ),
          ),
        ),
        if (tint != null) Positioned.fill(
          child: IgnorePointer(child: ColoredBox(color: tint!)),
        ),
        child,
      ],
    );
    return shape == null
        ? surface
        : ClipPath(
            clipper: ShapeBorderClipper(
              shape: shape!,
              textDirection: Directionality.of(context),
            ),
            clipBehavior: Clip.antiAlias,
            child: surface,
          );
  }
}
