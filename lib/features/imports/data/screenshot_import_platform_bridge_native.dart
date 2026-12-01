import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/portability/data_portability_file_bridge.dart';
import 'screenshot_import_platform_types.dart';

class ScreenshotImportPlatformBridge {
  const ScreenshotImportPlatformBridge();

  static const DataPortabilityFileBridge _files =
      DataPortabilityFileBridge();

  Future<List<ScreenshotImportPickedImage>> pickImages() =>
      _files.pickImages();

  Future<void> deleteTemporaryImages(Iterable<String> paths) async {
    for (final path in paths) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {
        // Android picker copies live in app cache. If a native handle lingers,
        // the startup cache sweep can retry later.
      }
    }
  }

  Widget image(String path, {BoxFit fit = BoxFit.contain}) {
    return Image.file(File(path), fit: fit);
  }
}
