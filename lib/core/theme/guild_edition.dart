import 'package:flutter/material.dart';

import 'app_theme_palette.dart';
import 'app_ui_style.dart';
import 'guild_visual_theme.dart';

enum GuildEdition {
  press('公会印务所', ['Songti SC', 'SimSun', 'Noto Serif CJK SC', 'serif'],
    AppThemeSemanticColors(
      primary: Color(0xffac3423), accent: Color(0xff80532c),
      background: Color(0xfff6efe1), surface: Color(0xfffffaf0),
      surfaceAlt: Color(0xffefe4ce), foreground: Color(0xff30271f),
      mutedForeground: Color(0xff715e4d), border: Color(0xffac957b),
    )),
  cyanotype('蓝晒画室', ['KaiTi', 'Kaiti SC', 'STKaiti', 'serif'],
    AppThemeSemanticColors(
      primary: Color(0xff1549b7), accent: Color(0xffb44310),
      background: Color(0xffedf6ff), surface: Color(0xfffcfeff),
      surfaceAlt: Color(0xffdfedff), foreground: Color(0xff10326e),
      mutedForeground: Color(0xff47628b), border: Color(0xff80a6d9),
    )),
  night('夜间编辑部', ['Microsoft YaHei', 'sans-serif'],
    AppThemeSemanticColors(
      primary: Color(0xffc3fa59), accent: Color(0xffc4abff),
      background: Color(0xff191720), surface: Color(0xff25222f),
      surfaceAlt: Color(0xff343040), foreground: Color(0xfffff9ef),
      mutedForeground: Color(0xffc4bbd6), border: Color(0xff756987),
    ));

  const GuildEdition(this.label, this.fonts, this.colors);

  final String label;
  final List<String> fonts;
  final AppThemeSemanticColors colors;

  TextStyle get heading => TextStyle(
    color: colors.foreground,
    fontFamilyFallback: fonts,
    fontWeight: this == night ? FontWeight.w900 : FontWeight.w700,
    letterSpacing: this == press ? 3 : 1,
    fontSize: 26,
  );

  ThemeData theme() {
    final base = GuildVisualTheme.build(
      ColorScheme.fromSeed(
        seedColor: colors.primary,
        brightness: this == night ? Brightness.dark : Brightness.light,
      ),
      style: AppUiStyle.minimal,
      semanticColors: colors,
    );
    final tokens = base.extension<GuildStyleTheme>()!;
    final type = base.textTheme;
    return base.copyWith(
      extensions: [tokens.copyWith(borderWidth: 1, cardRadius: this == night ? 10 : 2)],
      textTheme: type.copyWith(
        titleSmall: type.titleSmall?.copyWith(fontFamilyFallback: fonts, fontWeight: FontWeight.w800),
        titleLarge: type.titleLarge?.copyWith(fontFamilyFallback: fonts, fontWeight: FontWeight.w800),
        titleMedium: type.titleMedium?.copyWith(fontFamilyFallback: fonts, fontWeight: FontWeight.w700),
      ),
      appBarTheme: base.appBarTheme.copyWith(
        centerTitle: false,
        backgroundColor: colors.background,
        foregroundColor: colors.foreground,
        surfaceTintColor: Colors.transparent,
      ),
    );
  }
}

class GuildEditionScope extends InheritedWidget {
  const GuildEditionScope({
    required this.edition,
    required this.artwork,
    required super.child,
    super.key,
  });

  final GuildEdition? edition;
  final Widget? artwork;

  static GuildEditionScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GuildEditionScope>();

  @override
  bool updateShouldNotify(GuildEditionScope oldWidget) =>
      edition != oldWidget.edition || artwork != oldWidget.artwork;
}

/// The same printing marks appear on the selector and the workspace masthead.
class EditionMarks extends CustomPainter {
  const EditionMarks(this.edition);

  final GuildEdition edition;

  @override
  void paint(Canvas canvas, Size size) {
    final colors = edition.colors;
    final pen = Paint()..color = colors.primary;
    final y = size.height - 1;
    void rule(double start, double end, double height) =>
        canvas.drawLine(Offset(start, height), Offset(end, height), pen);
    switch (edition) {
      case GuildEdition.press:
        pen.color = colors.foreground;
        rule(0, size.width, y);
        for (double x = 0; x + 4 <= size.width; x += 8) {
          rule(x, x + 4, y - 4);
        }
      case GuildEdition.cyanotype:
        pen.color = colors.primary.withValues(alpha: .09);
        for (double x = 0; x < size.width; x += 16) {
          canvas.drawLine(Offset(x, 0), Offset(x, y), pen);
        }
        for (double h = y; h > 0; h -= 16) {
          rule(0, size.width, h);
        }
        pen.color = colors.primary;
        rule(0, size.width, y);
      case GuildEdition.night:
        pen.color = colors.accent;
        rule(0, size.width, y);
    }
    pen
      ..color = edition == GuildEdition.cyanotype ? colors.accent : colors.primary
      ..strokeWidth = 4;
    rule(0, size.width * .18, y - 1);
  }

  @override
  bool shouldRepaint(EditionMarks oldDelegate) => edition != oldDelegate.edition;
}
