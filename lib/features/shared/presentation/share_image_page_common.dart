import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Common original share-card page layout; the card and payload remain distinct.
class ShareImagePageLayout extends StatelessWidget {
  const ShareImagePageLayout({
    required this.title, required this.cardKey, required this.card,
    required this.details, required this.saving, required this.onSave,
    super.key,
  });

  final String title;
  final GlobalKey cardKey;
  final Widget card;
  final List<Widget> details;
  final bool saving;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 120),
        children: [
          Center(child: RepaintBoundary(key: cardKey, child: card)),
          const SizedBox(height: 18),
          ...details,
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 14),
        child: FilledButton.icon(
          onPressed: saving ? null : onSave,
          icon: saving
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.image_outlined),
          label: Text(saving ? '正在生成…' : '保存分享图片'),
        ),
      ),
    );
  }
}

Future<Uint8List> captureShareImagePng(
  GlobalKey cardKey, {
  required String notReadyMessage,
}) async {
  await WidgetsBinding.instance.endOfFrame;
  final boundary = cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) throw StateError(notReadyMessage);
  final image = await boundary.toImage(pixelRatio: 3);
  try {
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    final bytes = byteData?.buffer.asUint8List();
    if (bytes == null || bytes.isEmpty) {
      throw StateError('分享图片生成失败。');
    }
    return bytes;
  } finally {
    image.dispose();
  }
}
