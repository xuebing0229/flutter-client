import 'dart:convert';

import 'package:file_selector/file_selector.dart';

import '../web/web_platform_bridge.dart';
import 'theme_palette_transfer_service_common.dart';
import 'theme_palette_transfer_codec.dart';

class ThemePaletteTransferService extends ThemePaletteTransferServiceBase {
  const ThemePaletteTransferService({
    ThemePaletteTransferCodec codec = const ThemePaletteTransferCodec(),
  }) : super(codec);

  @override
  Future<bool> savePresetFile({
    required String fileName,
    required String source,
  }) async {
    final bytes = utf8.encode(source);
    webDownloadBytes(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/json',
    );
    return true;
  }

  @override
  Future<SharedThemePreset?> importFromFile() async {
    const typeGroup = XTypeGroup(
      label: '冒险者公会主题配色',
      extensions: <String>['agtheme', 'json'],
    );
    final picked =
        await openFile(acceptedTypeGroups: const <XTypeGroup>[typeGroup]);
    if (picked == null) return null;
    return readPreset(fileName: picked.name, read: picked.readAsString);
  }
}
