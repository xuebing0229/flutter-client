import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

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

  static AppImageFitMode byId(String? id) {
    for (final value in AppImageFitMode.values) {
      if (value.id == id) return value;
    }
    return AppImageFitMode.fit;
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
    if (this == forWindow(size) && size.width > 0 && size.height > 0 &&
        (this == mobile ? size.width < size.height : size.width > size.height)) {
      return size.aspectRatio;
    }
    return aspectRatio;
  }
}
