import 'dart:convert';

import 'package:flutter/material.dart';
import '../../../core/theme/guild_layered_material.dart';
import '../../../core/user_error_message.dart';

import '../../../core/theme/app_theme_background.dart';
import '../../../core/theme/app_theme_store.dart';
import '../../../core/theme/guild_visual_theme.dart';
import '../../shared/data/receipt_style_image_bridge.dart';
import '../../shared/presentation/layout_spacing.dart';
import '../../shared/presentation/screen_aspect_image_crop_page.dart';
import 'theme_color_picker.dart';

class ImageThemePage extends StatefulWidget {
  const ImageThemePage({
    required this.store,
    this.onBack,
    super.key,
  });

  final AppThemeStore store;
  final VoidCallback? onBack;

  @override
  State<ImageThemePage> createState() => _ImageThemePageState();
}

class _ImageThemePageState extends State<ImageThemePage> {
  static const ReceiptStyleImageBridge _imageBridge =
      ReceiptStyleImageBridge();

  double? _previewOpacity;
  String? _previewSource;
  MemoryImage? _previewImage;

  Future<void> _pickBackground() async {
    try {
      final picked = await _imageBridge.pickImage();
      if (picked == null) return;
      if (!mounted) return;
      final targets = await showDialog<List<AppBackgroundTarget>>(
        context: context,
        builder: (context) => GuildSimpleDialog(
          title: const Text('应用于'),
          children: [
            for (final target in AppBackgroundTarget.values)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, [target]),
                child: Row(children: [
                  Icon(target == AppBackgroundTarget.mobile
                      ? Icons.smartphone : Icons.monitor),
                  const SizedBox(width: 12),
                  Text(target.label),
                ]),
              ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, AppBackgroundTarget.values),
              child: const Row(children: [
                Icon(Icons.devices),
                SizedBox(width: 12),
                Text('双端'),
              ]),
            ),
          ],
        ),
      );
      if (targets == null || !mounted) return;
      final size = MediaQuery.sizeOf(context);
      final images = <AppBackgroundTarget, ({String base64, String name})>{};
      for (final target in targets) {
        final cropped = await showScreenAspectImageCropper(
          context: context,
          image: picked.bytes,
          title: '${target.label}背景',
          targetAspectRatio: target.cropRatio(size),
          showGestureHint: false,
        );
        if (cropped == null || !mounted) return;
        if (cropped.length > 5 * 1024 * 1024) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('裁切后的背景图仍超过 5 MB，请换一张尺寸稍小的图片'),
              behavior: SnackBarBehavior.floating,
            ),
          );
          return;
        }
        images[target] = (base64: base64Encode(cropped), name: picked.name);
      }
      await widget.store.setImageBackgrounds(images);
      await widget.store.setAppearanceMode(AppAppearanceMode.image);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(userErrorMessage(error, action: '导入背景图失败')),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _pickFontColor() async {
    final picked = await showThemeColorPicker(
      context: context,
      initialColor: widget.store.imageFontColor,
      title: '图片主题字体颜色',
    );
    if (picked != null && mounted) {
      await widget.store.setImageFontColorValue(picked.toARGB32());
    }
  }

  Future<void> _clearBackground() async {
    await widget.store.clearImageBackground();
    await widget.store.setAppearanceMode(AppAppearanceMode.color);
  }

  MemoryImage? _imageProvider(AppBackgroundTarget target) {
    final raw = widget.store.imageBackgroundFor(target);
    if (raw == _previewSource) return _previewImage;
    _previewSource = raw;
    try {
      _previewImage = raw == null || raw.isEmpty
          ? null : MemoryImage(base64Decode(raw));
    } catch (_) {
      _previewImage = null;
    }
    return _previewImage;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: widget.onBack == null
            ? null
            : IconButton(
                tooltip: '返回设置',
                onPressed: widget.onBack,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
        title: const Text(
          '图片主题',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: AnimatedBuilder(
        animation: widget.store,
        builder: (context, _) {
          final target = AppBackgroundTarget.forWindow(MediaQuery.sizeOf(context));
          final image = _imageProvider(target);
          final name = widget.store.imageBackgroundNameFor(target);
          final mode = widget.store.imageBackgroundMode;
          final fitMode = widget.store.imageFitMode;
          final font = widget.store.imageFontColor;
          final opacity = _previewOpacity ?? widget.store.imageBackgroundOpacity;
          final transparency = ((1.0 - opacity) * 100).round().toDouble();
          return ListView(
            padding: AppLayoutSpacing.pageScrollPadding(
              context,
              left: 16,
              top: 10,
              right: 16,
            ),
            children: [
              _ImageThemePreview(
                image: image,
                mode: mode,
                fitMode: fitMode,
                fontColor: font,
                opacity: opacity,
                baseColor: widget.store.imageBackgroundBaseColor,
              ),
              const SizedBox(height: 14),
              FilledButton.tonalIcon(
                onPressed: _pickBackground,
                icon: const Icon(Icons.image_outlined),
                label: Text(
                  widget.store.hasAnyImageBackground ? '更换背景图' : '选择背景图',
                ),
              ),
              if (name != null) ...[
                const SizedBox(height: 6),
                Text(
                  name,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if (image != null) ...[
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '背景透明度',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text('${transparency.round()}%'),
                  ],
                ),
                Slider(
                  value: transparency,
                  max: 100,
                  divisions: 100,
                  label: '${transparency.round()}%',
                  onChanged: (value) =>
                      setState(() => _previewOpacity = (100 - value) / 100),
                  onChangeEnd: (value) {
                    widget.store.setImageBackgroundOpacity((100 - value) / 100);
                    setState(() => _previewOpacity = null);
                  },
                ),
                const SizedBox(height: 10),
                Text(
                  '背景底色',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('黑底')),
                    ButtonSegment(value: false, label: Text('白底')),
                  ],
                  selected: {widget.store.imageBackgroundDarkBase},
                  onSelectionChanged: (value) =>
                      widget.store.setImageBackgroundDarkBase(value.first),
                ),
              ],
              const SizedBox(height: 22),
              Text(
                '显示方式',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 10),
              SegmentedButton<AppImageBackgroundMode>(
                segments: const [
                  ButtonSegment<AppImageBackgroundMode>(
                    value: AppImageBackgroundMode.cover,
                    icon: Icon(Icons.layers_clear_outlined),
                    label: Text('全图覆盖'),
                  ),
                  ButtonSegment<AppImageBackgroundMode>(
                    value: AppImageBackgroundMode.glass,
                    icon: Icon(Icons.blur_on_rounded),
                    label: Text('玻璃透明'),
                  ),
                ],
                selected: <AppImageBackgroundMode>{mode},
                onSelectionChanged: (value) =>
                    widget.store.setImageBackgroundMode(value.first),
              ),
              const SizedBox(height: 8),
              Text(
                mode.description,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                '图片适配',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 10),
              SegmentedButton<AppImageFitMode>(
                segments: const [
                  ButtonSegment<AppImageFitMode>(
                    value: AppImageFitMode.fit,
                    icon: Icon(Icons.fit_screen_outlined),
                    label: Text('完整适应'),
                  ),
                  ButtonSegment<AppImageFitMode>(
                    value: AppImageFitMode.fill,
                    icon: Icon(Icons.fullscreen_rounded),
                    label: Text('铺满屏幕'),
                  ),
                ],
                selected: <AppImageFitMode>{fitMode},
                onSelectionChanged: (value) =>
                    widget.store.setImageFitMode(value.first),
              ),
              const SizedBox(height: 8),
              Text(
                fitMode.description,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 18),
              Card(
                child: ListTile(
                  onTap: _pickFontColor,
                  leading: const Icon(Icons.format_color_text_rounded),
                  title: const Text('字体颜色'),
                  subtitle: const Text('图片主题单独使用，不会改动彩色主题的文字颜色'),
                  trailing: Container(
                    width: 44,
                    height: 34,
                    decoration: BoxDecoration(
                      color: font,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.store.hasAnyImageBackground) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _clearBackground,
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: const Text('清除图片背景'),
                ),
              ],
              const SizedBox(height: 26),
            ],
          );
        },
      ),
    );
  }
}

class _ImageThemePreview extends StatelessWidget {
  const _ImageThemePreview({
    required this.image,
    required this.mode,
    required this.fitMode,
    required this.fontColor,
    required this.opacity,
    required this.baseColor,
  });

  final MemoryImage? image;
  final AppImageBackgroundMode mode;
  final AppImageFitMode fitMode;
  final Color fontColor;
  final double opacity;
  final Color baseColor;

  @override
  Widget build(BuildContext context) {
    final image = this.image;
    if (image == null) {
      return Container(
        height: 210,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.add_photo_alternate_outlined, size: 40),
            SizedBox(height: 10),
            Text('先选择一张背景图'),
          ],
        ),
      );
    }

    final surfaceStyle = GuildStyleTheme.of(context);

    final screenAspectRatio = MediaQuery.sizeOf(context).aspectRatio;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: 240,
          maxHeight: 320,
        ),
        child: AspectRatio(
          aspectRatio: screenAspectRatio,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: baseColor,
                  child: Image(
                    image: image,
                    opacity: AlwaysStoppedAnimation(opacity),
                    fit: switch (fitMode) {
                      AppImageFitMode.fit => BoxFit.contain,
                      AppImageFitMode.fill => BoxFit.cover,
                    },
                    alignment: Alignment.center,
                    gaplessPlayback: true,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(
                    '冒险者公会',
                    style: TextStyle(
                      color: fontColor,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      shadows: const [
                        Shadow(
                          blurRadius: 4,
                          color: Color(0x66000000),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  GuildStyledSurface(
                    role: GuildSurfaceRole.content,
                    borderRadius: surfaceStyle.cardBorderRadius,
                    backdropAvailable: surfaceStyle.isGlass,
                    backgroundColor: mode == AppImageBackgroundMode.cover
                        ? Colors.transparent
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            mode == AppImageBackgroundMode.glass
                                ? '玻璃透明模式'
                                : '全图覆盖模式',
                            style: TextStyle(
                              color: fontColor,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '示例排单 · 剩余 3 天',
                            style: TextStyle(
                              color: fontColor.withValues(alpha: 0.78),
                            ),
                          ),
                        ],
                      ),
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
