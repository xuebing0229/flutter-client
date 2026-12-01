import 'dart:typed_data';

import 'data_portability_file_bridge.dart';

class PngImageExporter {
  const PngImageExporter();

  static const DataPortabilityFileBridge _files = DataPortabilityFileBridge();

  Future<bool> export({
    required String fileName,
    required Uint8List bytes,
  }) {
    return _files.exportImage(fileName: fileName, bytes: bytes);
  }
}
