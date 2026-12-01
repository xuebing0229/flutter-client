import 'app_theme_palette.dart';
import 'theme_palette_transfer_codec.dart';

/// The original native transfer workflow; only reading and saving files
/// require platform-specific adapters.
abstract class ThemePaletteTransferServiceBase {
  const ThemePaletteTransferServiceBase(this.codec);

  final ThemePaletteTransferCodec codec;

  String shareCode(AppThemePalette palette) => codec.encodeShareCode(palette);
  SharedThemePreset decode(String raw) => codec.decode(raw);

  Future<bool> exportPalette(AppThemePalette palette) => savePresetFile(
    fileName: '${safeThemePresetFileName(palette.name)}.agtheme',
    source: codec.encodeFile(palette),
  );

  Future<SharedThemePreset> readPreset({
    required String fileName,
    required Future<String> Function() read,
  }) async {
    validateThemePresetFileName(fileName);
    return decode(await read());
  }

  Future<bool> savePresetFile({
    required String fileName,
    required String source,
  });

  Future<SharedThemePreset?> importFromFile();
}
