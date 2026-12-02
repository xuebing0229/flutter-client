import 'package:flutter/material.dart';
import '../../../core/user_error_message.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class GuildQrScanPage extends StatefulWidget {
  const GuildQrScanPage({
    required this.title,
    required this.heading,
    required this.description,
    required this.validate,
    this.headingWeight = FontWeight.w700,
    super.key,
  });

  final String title;
  final String heading;
  final String description;
  final void Function(String) validate;
  final FontWeight headingWeight;

  @override
  State<GuildQrScanPage> createState() =>
      _GuildQrScanPageState();
}

class _GuildQrScanPageState extends State<GuildQrScanPage> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );

  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_busy) return;

    String? raw;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue?.trim();
      if (value != null && value.isNotEmpty) {
        raw = value;
        break;
      }
    }
    if (raw == null) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    await _controller.stop();

    try {
      widget.validate(raw);
      if (!mounted) return;
      Navigator.of(context).pop(raw);
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() => _error = userErrorMessage(error));
      await _controller.start();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = userErrorMessage(error, action: '二维码识别失败'));
      await _controller.start();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(
                  controller: _controller,
                  onDetect: _onDetect,
                ),
                Center(
                  child: IgnorePointer(
                    child: Container(
                      width: 250,
                      height: 250,
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: Colors.white,
                          width: 3,
                        ),
                        borderRadius: BorderRadius.circular(24),
                      ),
                    ),
                  ),
                ),
                if (_busy)
                  const ColoredBox(
                    color: Colors.black54,
                    child: Center(child: CircularProgressIndicator()),
                  ),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            color: colors.surface,
            child: Column(
              children: [
                Text(
                  widget.heading,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: widget.headingWeight),
                ),
                const SizedBox(height: 6),
                Text(
                  widget.description,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.error),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
