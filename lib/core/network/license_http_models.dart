class LicenseHttpResponse {
  const LicenseHttpResponse({
    required this.statusCode,
    required this.body,
  });

  final int statusCode;
  final String body;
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
