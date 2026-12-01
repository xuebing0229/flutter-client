import 'dart:io';

import '../portability/data_portability_file_bridge.dart';
import 'theme_palette_transfer_service_common.dart';
import 'theme_palette_transfer_codec.dart';

class ThemePaletteTransferService extends ThemePaletteTransferServiceBase {
  const ThemePaletteTransferService({
    ThemePaletteTransferCodec codec = const ThemePaletteTransferCodec(),
    DataPortabilityFileBridge fileBridge = const DataPortabilityFileBridge(),
  })  : _fileBridge = fileBridge,
        super(codec);

  final DataPortabilityFileBridge _fileBridge;

  @override
  Future<bool> savePresetFile({
    required String fileName,
    required String source,
  }) async {
    final temporary =
        await Directory.systemTemp.createTemp('adventurers-guild-theme-');
    final file = File(
      '${temporary.path}${Platform.pathSeparator}$fileName',
    );
    try {
      await file.writeAsString(source, flush: true);
      return await _fileBridge.exportLocalFile(
        sourcePath: file.path,
        fileName: fileName,
        mimeType: 'application/json',
      );
    } finally {
      try {
        if (await temporary.exists()) await temporary.delete(recursive: true);
      } catch (_) {}
    }
  }

  @override
  Future<SharedThemePreset?> importFromFile() async {
    final picked = await _fileBridge.pickThemePresetFile();
    if (picked == null) return null;
    final file = File(picked.path);
    try {
      return await readPreset(fileName: picked.name, read: file.readAsString);
    } finally {
      if (picked.temporary) {
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
    }
  }
}
