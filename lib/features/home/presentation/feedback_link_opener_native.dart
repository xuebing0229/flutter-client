import 'dart:io';

import 'package:flutter/services.dart';

Future<void> openFeedbackLink(String url) async {
  if (Platform.isAndroid) {
    await const MethodChannel('app.feedback').invokeMethod<void>(
      'openUrl', <String, String>{'url': url},
    );
  } else if (Platform.isWindows) {
    await Process.start('explorer.exe', [url], mode: ProcessStartMode.detached);
  } else {
    throw UnsupportedError('暂不支持在当前设备打开浏览器');
  }
}
