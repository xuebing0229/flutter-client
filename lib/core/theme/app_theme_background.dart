import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'guild_image_backdrop.dart';

const imageThemeSystemUiChannel = MethodChannel('app.image_theme_system_ui');

/// The image theme paints the entire window, including Android system bars.
/// Before entering the theme, the Flutter viewport can still exclude those
/// bars. Ask the existing native bridge for the future edge-to-edge bounds.
Future<Size> imageThemeWindowSize(BuildContext context) async {
  final paintedSize = GuildImageBackground.maybeWindowSizeOf(context);
  if (paintedSize != null) return paintedSize;
  final size = MediaQuery.sizeOf(context);
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return size;
  final pixelRatio = View.of(context).devicePixelRatio;
  try {
    final pixels = await imageThemeSystemUiChannel.invokeListMethod<int>(
      'imageThemeWindowSize',
    );
    if (pixels != null && pixels.length == 2 &&
        pixels[0] > 0 && pixels[1] > 0) {
      return Size(pixels[0] / pixelRatio, pixels[1] / pixelRatio);
    }
  } on MissingPluginException {
    return size;
  } on PlatformException {
    return size;
  }
  return size;
}


enum AppAppearanceMode {
  color(id: 'color', label: '彩色主题'),
  image(id: 'image', label: '图片主题');

  const AppAppearanceMode({
    required this.id,
    required this.label,
  });

  final String id;
  final String label;

  static AppAppearanceMode byId(String? id) {
    for (final value in AppAppearanceMode.values) {
      if (value.id == id) return value;
    }
    return AppAppearanceMode.color;
  }
}

enum AppImageBackgroundMode {
  cover(
    id: 'cover',
    label: '全图覆盖',
    description: '背景图延伸到控件表面，控件仍保留边框、圆角和凸起层次。',
  ),
  glass(
    id: 'glass',
    label: '玻璃透明',
    description: '背景图位于最底层，卡片、面板和控件使用透明玻璃效果。',
  );

  const AppImageBackgroundMode({
    required this.id,
    required this.label,
    required this.description,
  });

  final String id;
  final String label;
  final String description;

  static AppImageBackgroundMode byId(String? id) {
    for (final value in AppImageBackgroundMode.values) {
      if (value.id == id) return value;
    }
    return AppImageBackgroundMode.glass;
  }
}

enum AppImageFitMode {
  fit(
    id: 'fit',
    label: '完整适应',
    description: '完整显示背景图，不再为了铺满屏幕强行放大裁切。',
  ),
  fill(
    id: 'fill',
    label: '铺满屏幕',
    description: '铺满整个窗口；图片比例不同时会裁掉边缘。',
  );

  const AppImageFitMode({
    required this.id,
    required this.label,
    required this.description,
  });

  final String id;
  final String label;
  final String description;

  BoxFit get boxFit => switch (this) {
    AppImageFitMode.fit => BoxFit.contain,
    AppImageFitMode.fill => BoxFit.cover,
  };

  static AppImageFitMode byId(String? id) {
    for (final value in AppImageFitMode.values) {
      if (value.id == id) return value;
    }
    return AppImageFitMode.fill;
  }
}


enum AppBackgroundTarget {
  mobile('手机端', 9 / 16, 'imageThemeMobileAsset'),
  desktop('电脑端', 16 / 9, 'imageThemeDesktopAsset');

  const AppBackgroundTarget(this.label, this.aspectRatio, this.syncKey);

  final String label;
  final double aspectRatio;
  final String syncKey;

  static AppBackgroundTarget forWindow([Size? size]) {
    if (kIsWeb && size != null) {
      return size.width >= 900 ? desktop : mobile;
    }
    return switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS => mobile,
      _ => desktop,
    };
  }

  double cropRatio(Size size) {
    if (this == forWindow(size) && size.width > 0 && size.height > 0) {
      return size.aspectRatio;
    }
    return aspectRatio;
  }
}
