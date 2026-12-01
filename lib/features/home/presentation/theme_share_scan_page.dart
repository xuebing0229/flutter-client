import 'package:flutter/material.dart';

import '../../../core/theme/theme_palette_transfer.dart';
import '../../shared/presentation/guild_qr_scan_page.dart';

class ThemeShareScanPage extends StatelessWidget {
  const ThemeShareScanPage({super.key});

  static const _transfer = ThemePaletteTransferService();

  @override
  Widget build(BuildContext context) => GuildQrScanPage(
    title: '扫描配色二维码',
    heading: '扫描冒险者公会主题分享图里的二维码',
    description: '识别后会先展示配色预览，不会直接覆盖你正在使用的方案。',
    headingWeight: FontWeight.w800,
    validate: (raw) { _transfer.decode(raw); },
  );
}
