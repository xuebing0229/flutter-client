import 'dart:typed_data';

import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/material.dart';

Future<Uint8List?> showScreenAspectImageCropper({
  required BuildContext context,
  required Uint8List image,
  String title = '裁切背景图',
  double? targetAspectRatio,
  bool showGestureHint = true,
}) {
  final size = MediaQuery.sizeOf(context);
  final aspectRatio = targetAspectRatio ?? (size.width > 0 && size.height > 0
      ? size.width / size.height
      : 9 / 16);

  return Navigator.of(context).push<Uint8List>(
    MaterialPageRoute<Uint8List>(
      fullscreenDialog: true,
      builder: (_) => ScreenAspectImageCropPage(
        image: image,
        aspectRatio: aspectRatio,
        title: title,
        showGestureHint: showGestureHint,
      ),
    ),
  );
}

class ScreenAspectImageCropPage extends StatefulWidget {
  const ScreenAspectImageCropPage({
    required this.image,
    required this.aspectRatio,
    required this.title,
    this.showGestureHint = true,
    super.key,
  });

  final Uint8List image;
  final double aspectRatio;
  final String title;
  final bool showGestureHint;

  @override
  State<ScreenAspectImageCropPage> createState() =>
      _ScreenAspectImageCropPageState();
}

class _ScreenAspectImageCropPageState
    extends State<ScreenAspectImageCropPage> {
  final CropController _controller = CropController();
  bool _cropping = false;
  final _frame = ValueNotifier<Rect?>(null);
  Rect? _imageRect;

  @override
  void dispose() {
    _frame.dispose();
    super.dispose();
  }

  void _moveFrame(Offset delta, Size viewport) {
    final frame = _frame.value;
    final image = _imageRect;
    if (frame == null || image == null) return;
    final visible = image.intersect(Offset.zero & viewport);
    final bounds = visible.width >= frame.width && visible.height >= frame.height
        ? visible : image;
    final dx = delta.dx.clamp(bounds.left - frame.left,
        bounds.right - frame.right).toDouble();
    final dy = delta.dy.clamp(bounds.top - frame.top,
        bounds.bottom - frame.bottom).toDouble();
    _controller.cropRect = frame.shift(Offset(dx, dy));
  }

  // The crop library already handles image pan/zoom and corner resizing.
  // Only the four frame edges receive the extra translation gesture; leave
  // its corner hit targets and the image itself untouched.
  Widget _frameEdges(Rect frame, Size viewport) {
    const corner = 16.0;
    const hitWidth = 20.0;
    Widget edge(Rect rect) => Positioned.fromRect(
      rect: rect,
      child: MouseRegion(
        cursor: SystemMouseCursors.move,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: _cropping ? null : (details) =>
              _moveFrame(details.delta, viewport),
          child: const SizedBox.expand(),
        ),
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fromRect(
          rect: frame,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 1),
              ),
            ),
          ),
        ),
        if (frame.width > corner * 2) ...[
          edge(Rect.fromLTWH(frame.left + corner, frame.top - hitWidth / 2,
              frame.width - corner * 2, hitWidth)),
          edge(Rect.fromLTWH(frame.left + corner, frame.bottom - hitWidth / 2,
              frame.width - corner * 2, hitWidth)),
        ],
        if (frame.height > corner * 2) ...[
          edge(Rect.fromLTWH(frame.left - hitWidth / 2, frame.top + corner,
              hitWidth, frame.height - corner * 2)),
          edge(Rect.fromLTWH(frame.right - hitWidth / 2, frame.top + corner,
              hitWidth, frame.height - corner * 2)),
        ],
      ],
    );
  }

  void _crop() {
    if (_cropping) return;
    setState(() => _cropping = true);
    _controller.crop();
  }

  void _handleCropped(CropResult result) {
    if (!mounted) return;

    switch (result) {
      case CropSuccess(:final croppedImage):
        Navigator.of(context).pop(croppedImage);
      case CropFailure(:final cause):
        setState(() => _cropping = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('裁切失败：$cause'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final desktop = switch (Theme.of(context).platform) {
      TargetPlatform.windows || TargetPlatform.macOS || TargetPlatform.linux =>
        true,
      _ => false,
    };
    final editorTheme = ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      colorSchemeSeed: const Color(0xFF7C8FD6),
    );

    return Theme(
      data: editorTheme,
      child: PopScope(
        canPop: !_cropping,
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text(widget.title),
          ),
          body: SafeArea(
            top: false,
            child: Column(
              children: [
                if (widget.showGestureHint) Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                  child: Text(
                    desktop
                        ? '拖动裁剪框或图片，拉动四角调整裁剪框，滚轮向上放大、向下缩小图片。'
                        : '拖动裁剪框或图片，拉动四角调整裁剪框，双指缩放图片。',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white70,
                      height: 1.4,
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: LayoutBuilder(
                        builder: (context, constraints) => Stack(
                          fit: StackFit.expand,
                          children: [
                            Crop(
                        controller: _controller,
                        image: widget.image,
                        aspectRatio: widget.aspectRatio,
                        initialRectBuilder:
                            InitialRectBuilder.withSizeAndRatio(
                          size: 0.8,
                          aspectRatio: widget.aspectRatio,
                        ),
                        interactive: true,
                        onMoved: (rect, _) => _frame.value = rect,
                        onImageMoved: (rect) => _imageRect = rect,
                        fixCropRect: false,
                        willUpdateScale: (scale) => scale <= 8,
                        baseColor: Colors.black,
                        maskColor: Colors.black.withValues(alpha: 0.58),
                        filterQuality: FilterQuality.high,
                        progressIndicator: const Center(
                          child: CircularProgressIndicator(),
                        ),
                        onCropped: _handleCropped,
                            ),
                            ValueListenableBuilder<Rect?>(
                              valueListenable: _frame,
                              builder: (context, frame, _) => frame == null
                                  ? const SizedBox.shrink()
                                  : _frameEdges(frame, constraints.biggest),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _cropping
                              ? null
                              : () => Navigator.of(context).pop(),
                          child: const Text('取消'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _cropping ? null : _crop,
                          icon: _cropping
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.crop_rounded),
                          label: Text(_cropping ? '处理中' : '使用这张'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
