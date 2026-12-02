import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import '../../../core/user_error_message.dart';
import 'package:flutter/rendering.dart';

/// Common original share-card page layout; the card and payload remain distinct.
class ShareImagePageLayout extends StatefulWidget {
  const ShareImagePageLayout({
    required this.title, required this.cardKey, required this.card,
    required this.details, required this.onSave, required this.successMessage,
    super.key,
  });

  final String title;
  final GlobalKey cardKey;
  final Widget card;
  final List<Widget> details;
  final Future<bool> Function() onSave;
  final String successMessage;

  @override
  State<ShareImagePageLayout> createState() => _ShareImagePageLayoutState();
}

class _ShareImagePageLayoutState extends State<ShareImagePageLayout> {
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final saved = await widget.onSave();
      if (!mounted || !saved) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.successMessage)),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(userErrorMessage(error, action: '生成分享图片失败'))),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 120),
        children: [
          Center(child: RepaintBoundary(key: widget.cardKey, child: widget.card)),
          const SizedBox(height: 18),
          ...widget.details,
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 14),
        child: FilledButton.icon(
          onPressed: _saving ? null : _save,
          icon: _saving
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.image_outlined),
          label: Text(_saving ? '正在生成…' : '保存分享图片'),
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
