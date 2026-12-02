import 'dart:convert';

class LicenseHttpResponse {
  const LicenseHttpResponse({
    required this.statusCode,
    required this.body,
  });

  final int statusCode;
  final String body;

  Map<String, dynamic>? decodeJsonObject() {
    if (body.isEmpty) return null;
    final decoded = jsonDecode(body);
    return decoded is Map
        ? decoded.map((key, value) => MapEntry(key.toString(), value))
        : null;
  }
}

class LicenseHttpTransportException implements Exception {
  const LicenseHttpTransportException(this.message, {required this.code});

  static const timeout = LicenseHttpTransportException(
    '连接激活服务器超时，请检查网络后重试。', code: 'timeout',
  );
  static const unavailable = LicenseHttpTransportException(
    '暂时无法连接激活服务器，请检查网络后重试。', code: 'network_unavailable',
  );

  final String message;
  final String code;

  @override
  String toString() => message;
}

Uri? parseLicenseServiceUri(String root, String path) {
  final uri = Uri.tryParse('$root$path');
  if (uri == null || uri.host.isEmpty) return null;
  final loopbackHttp = uri.scheme == 'http' &&
      (uri.host == '127.0.0.1' || uri.host == 'localhost' || uri.host == '::1');
  return uri.scheme == 'https' || loopbackHttp ? uri : null;
}
