import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../../../core/user_error_message.dart';
import 'package:image/image.dart' as img;

import '../../shared/data/receipt_style_image_bridge.dart';
import 'avatar_crop_page.dart';

const _imageBridge = ReceiptStyleImageBridge();

/// Shared native avatar selection, crop, compression and save flow.
Future<void> editAccountAvatar(
  BuildContext context, {
  required Future<void> Function(List<int>) save,
}) async {
  try {
    final cropped = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute<Uint8List>(
        builder: (_) => AvatarCropPage(
          pickImage: () async => (await _imageBridge.pickImage())?.bytes,
        ),
      ),
    );
    if (!context.mounted || cropped == null) return;

    final croppedImage = img.decodeImage(cropped);
    if (croppedImage == null) {
      throw const FormatException('头像裁剪结果无效。');
    }

    var processed = croppedImage;
    if (processed.width > 320 || processed.height > 320) {
      processed = processed.width >= processed.height
          ? img.copyResize(processed, width: 320)
          : img.copyResize(processed, height: 320);
    }

    var encoded = img.encodeJpg(processed, quality: 82);
    if (encoded.length > 192 * 1024) {
      encoded = img.encodeJpg(processed, quality: 72);
    }
    if (encoded.length > 192 * 1024) {
      processed = processed.width >= processed.height
          ? img.copyResize(processed, width: 256)
          : img.copyResize(processed, height: 256);
      encoded = img.encodeJpg(processed, quality: 72);
    }

    await save(encoded);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('头像已更新，并会随账号数据同步')),
    );
  } on FormatException catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(userErrorMessage(error))),
    );
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(userErrorMessage(error, action: '头像更新失败'))),
    );
  }
}
