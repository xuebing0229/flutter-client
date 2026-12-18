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

  static Size? maybeWindowSizeOf(BuildContext context) =>
      _ImageBackdropScope.maybeOf(context)?.windowSize;

  @override
  State<GuildImageBackground> createState() => _GuildImageBackgroundState();
}

class _GuildImageBackgroundState extends State<GuildImageBackground> {
  final _link = LayerLink();
  final _windowKey = GlobalKey();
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
        windowKey: _windowKey,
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
                key: _windowKey,
                link: _link,
                child: RepaintBoundary(
                  child: GuildBackgroundImage(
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

class GuildBackgroundImage extends StatefulWidget {
  const GuildBackgroundImage({
    required this.image,
    required this.baseColor,
    required this.opacity,
    required this.fit,
    super.key,
  });

  final MemoryImage image;
  final Color baseColor;
  final double opacity;
  final BoxFit fit;

  @override
  State<GuildBackgroundImage> createState() => _GuildBackgroundImageState();
}

class _GuildBackgroundImageState extends State<GuildBackgroundImage>
    with SingleTickerProviderStateMixin {
  // RenderImage listens to its opacity animation to invalidate paint.
  // Replacing an AlwaysStoppedAnimation does not notify those listeners.
  // Keep the animation identity stable and notify on each slider update.
  late final AnimationController _opacity = AnimationController(
    vsync: this,
    value: widget.opacity,
  );

  @override
  void didUpdateWidget(covariant GuildBackgroundImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.opacity != widget.opacity) {
      _opacity.value = widget.opacity;
    }
  }

  @override
  void dispose() {
    _opacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: widget.baseColor,
    child: Image(
      image: widget.image,
      opacity: _opacity,
      fit: widget.fit,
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
    required this.windowKey,
    required this.windowSize,
    required this.image,
    required this.baseColor,
    required this.opacity,
    required this.fit,
    required super.child,
  });

  final LayerLink link;
  final GlobalKey windowKey;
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
    Widget background = GuildBackgroundImage(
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


/// Native Material dialogs, sheets and popup menus own their layout and ink.
/// Install the same window image in their existing Material paint layer,
/// below their own content and above all previously painted page widgets.
class GuildMaterialBackdrop extends StatefulWidget {
  const GuildMaterialBackdrop({required this.child, super.key});

  final Widget child;

  @override
  State<GuildMaterialBackdrop> createState() => _GuildMaterialBackdropState();
}

class _GuildMaterialBackdropState extends State<GuildMaterialBackdrop> {
  _BackgroundInk? _ink;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  Animation<double>? _animation;

  void _detach() {
    _animation?.removeListener(_repaint);
    _animation = null;
    if (_listener != null) _stream?.removeListener(_listener!);
    _listener = null;
    _stream = null;
    _ink?.dispose();
    _ink = null;
  }

  void _repaint() => _ink?.controller.markNeedsPaint();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _detach();
    final backdrop = _ImageBackdropScope.maybeOf(context);
    if (backdrop == null) return;
    final material = context.findAncestorWidgetOfExactType<Material>();
    final controller = Material.maybeOf(context);
    if (controller == null || controller is! RenderBox || material == null) return;

    final tint = controller.color ?? Colors.transparent;
    if (tint.a == 1) return;
    final shape = material.shape ?? RoundedRectangleBorder(
      borderRadius: material.borderRadius ??
          (material.type == MaterialType.card
              ? BorderRadius.circular(2)
              : BorderRadius.zero),
    );
    final ink = _BackgroundInk(
      controller: controller,
      referenceBox: controller as RenderBox,
      backdrop: backdrop,
      shape: shape,
      direction: Directionality.of(context),
      tint: tint,
    );
    _ink = ink;
    _animation = ModalRoute.of(context)?.animation;
    _animation?.addListener(_repaint);
    _stream = backdrop.image.resolve(createLocalImageConfiguration(context));
    _listener = ImageStreamListener((info, _) {
      ink.setImage(info);
    });
    _stream!.addListener(_listener!);
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _BackgroundInk extends InkFeature {
  _BackgroundInk({
    required super.controller,
    required super.referenceBox,
    required this.backdrop,
    required this.shape,
    required this.direction,
    required this.tint,
  }) {
    (_layers[controller] ??= <_BackgroundInk>{}).add(this);
    controller.addInkFeature(this);
  }

  static final _layers = Expando<Set<_BackgroundInk>>();

  final _ImageBackdropScope backdrop;
  final ShapeBorder shape;
  final TextDirection direction;
  final Color tint;
  ImageInfo? _info;

  void setImage(ImageInfo info) {
    _info?.dispose();
    _info = info;
    controller.markNeedsPaint();
  }

  @override
  void paintFeature(Canvas canvas, Matrix4 transform) {
    if (_layers[controller]?.firstOrNull != this) return;
    final root = backdrop.windowKey.currentContext?.findRenderObject();
    if (root is! RenderBox || !root.attached || !referenceBox.attached) return;
    final rootToLocal = referenceBox.getTransformTo(root);
    if (rootToLocal.invert() == 0) return;
    final rect = Offset.zero & referenceBox.size;
    canvas.save();
    canvas.transform(transform.storage);
    canvas.clipPath(shape.getOuterPath(rect, textDirection: direction));
    canvas.drawRect(rect, Paint()..color = backdrop.baseColor);
    final info = _info;
    if (info != null && backdrop.opacity > 0) {
      canvas.save();
      canvas.transform(rootToLocal.storage);
      paintImage(
        canvas: canvas,
        rect: Offset.zero & backdrop.windowSize,
        image: info.image,
        scale: info.scale,
        fit: backdrop.fit,
        alignment: Alignment.center,
        opacity: backdrop.opacity,
        filterQuality: FilterQuality.medium,
      );
      canvas.restore();
    }
    canvas.drawRect(rect, Paint()..color = tint);
    canvas.restore();
  }

  @override
  void dispose() {
    _layers[controller]?.remove(this);
    _info?.dispose();
    super.dispose();
  }
}
