import 'dart:typed_data';

import '../../../core/web/web_platform_bridge.dart';
import '../../../core/portability/png_image_exporter.dart';
import 'receipt_style_image_types.dart';

class ReceiptStyleImageBridge {
  const ReceiptStyleImageBridge();

  Future<PickedReceiptStyleImage?> pickImage() async {
    final picked = await webPickImage();
    if (picked == null) return null;
    return PickedReceiptStyleImage(
      name: picked.name,
      bytes: picked.bytes,
    );
  }

  Future<bool> exportImage({
    required String fileName,
    required Uint8List bytes,
  }) => const PngImageExporter().export(fileName: fileName, bytes: bytes);
}
