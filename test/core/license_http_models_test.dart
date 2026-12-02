import 'package:flutter_app/core/network/license_http_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('license service permits HTTPS and loopback HTTP only', () {
    expect(parseLicenseServiceUri('https://example.com', '/v1/activate')?.path,
        '/v1/activate');
    expect(parseLicenseServiceUri('http://localhost:8080', '/v1/activate'),
        isNotNull);
    expect(parseLicenseServiceUri('http://127.0.0.1:8080', '/v1/activate'),
        isNotNull);
    expect(parseLicenseServiceUri('http://[::1]:8080', '/v1/activate'),
        isNotNull);
    expect(parseLicenseServiceUri('http://example.com', '/v1/activate'), isNull);
    expect(parseLicenseServiceUri('ftp://localhost', '/v1/activate'), isNull);
    expect(parseLicenseServiceUri('', '/v1/activate'), isNull);
  });

  test('license response retains object, empty and malformed semantics', () {
    expect(const LicenseHttpResponse(statusCode: 200, body: '{"id":"x"}')
        .decodeJsonObject(), {'id': 'x'});
    expect(const LicenseHttpResponse(statusCode: 200, body: '').decodeJsonObject(),
        isNull);
    expect(const LicenseHttpResponse(statusCode: 200, body: '[]').decodeJsonObject(),
        isNull);
    expect(() => const LicenseHttpResponse(statusCode: 200, body: '{')
        .decodeJsonObject(), throwsFormatException);
  });
}
