import 'package:flutter/foundation.dart';

/// Convert an exception at the presentation boundary, not in the data layer.
/// Raw transport diagnostics stay in the original status and diagnostic logs.
String userErrorMessage(
  Object error, {
  String? action,
  String fallback = '发生异常，请稍后重试。',
}) {
  final raw = error.toString().trim();
  if (action != null) debugPrint('$action：$raw');
  final lower = raw.toLowerCase();
  final String detail;
  if (lower.contains('no connected device has the required version of this file')) {
    final category = switch (lower.replaceAll('\\', '/')) {
      final path when path.contains('account-states/') => '账号信息',
      final path when path.contains('gc-acks/') => '同步历史确认记录',
      final path when path.contains('revocation-acks/') => '设备解绑确认记录',
      final path when path.contains('assets/theme-backgrounds/') => '自定义背景图片',
      final path when path.contains('assets/receipt-backgrounds/') => '小票背景图片',
      final path when path.contains('assets/order-reference-images/') => '参考图',
      final path when path.contains('settings/') => '界面设置',
      final path when path.contains('orders/') => '排单',
      final path when path.contains('products/') => '成品',
      final path when path.contains('node-presets/') => '节点预设',
      final path when path.contains('focus-sessions/') => '专注记录',
      _ => null,
    };
    detail = '暂无在线设备持有所需的数据版本。'
        '${category == null ? '' : '未同步内容：$category。'}'
        '请打开最近同步过的设备并保持同步开启。';
  } else if (lower.contains('no space left on device') ||
      lower.contains('disk full') || lower.contains('quotaexceedederror')) {
    detail = '设备存储空间不足，请清理空间后重试。';
  } else if (lower.contains('permission denied') ||
      lower.contains('access is denied') || lower.contains('notallowederror')) {
    detail = '没有所需的访问权限，请检查设备存储权限或浏览器权限。';
  } else if (lower.contains('timed out') || lower.contains('timeoutexception')) {
    detail = '操作超时，请检查网络或设备状态后重试。';
  } else if (lower.contains('connection refused') ||
      lower.contains('network is unreachable') ||
      lower.contains('failed host lookup') ||
      lower.contains('connection reset') ||
      lower.contains('socketexception') ||
      lower.contains('failed to fetch')) {
    detail = '网络连接失败，请检查网络后重试。';
  } else if (lower.contains('no such file or directory') ||
      lower.contains('pathnotfoundexception')) {
    detail = '所需文件不存在，请重新选择或等待同步完成后重试。';
  } else {
    var message = raw.replaceFirst(
      RegExp(r'^(?:Bad state|FormatException|StateError|Exception):\s*'),
      '',
    );
    if (RegExp(r'^[\u3400-\u9fff]').hasMatch(message)) {
      final separator = message.indexOf(RegExp(r'[:：]'));
      if (separator >= 0 &&
          RegExp(r'^[\s]*(?:[A-Za-z_]+(?:Exception|Error)\b|Bad state:|Unexpected\b|[a-z]+:\s|[A-Za-z]+\s+[a-z]+\s)', caseSensitive: false)
              .hasMatch(message.substring(separator + 1))) {
        message = '${message.substring(0, separator)}。请稍后重试。';
      }
      detail = message;
    } else {
      detail = fallback;
    }
  }
  if (action == null || detail.startsWith(action)) return detail;
  return '$action：$detail';
}
