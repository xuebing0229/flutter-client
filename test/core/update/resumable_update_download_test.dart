import 'dart:io';

import 'package:flutter_app/core/update/resumable_update_download.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const downloader = ResumableUpdateDownload(userAgent: 'test');
  late Directory dir;
  late HttpServer server;
  late File target;
  final payload = List<int>.generate(100, (i) => i);
  late List<String?> ranges;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('update-test-');
    target = File('${dir.path}/update.zip');
    ranges = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final range = request.headers.value(HttpHeaders.rangeHeader);
      ranges.add(range);
      final offset = range == null ? 0 : int.parse(range.substring(6, range.length - 1));
      if (offset >= payload.length) {
        request.response.statusCode = 416;
        request.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */${payload.length}');
      } else {
        if (offset > 0) {
          request.response.statusCode = 206;
          request.response.headers.set(HttpHeaders.contentRangeHeader,
              'bytes $offset-${payload.length - 1}/${payload.length}');
        }
        request.response.add(payload.sublist(offset));
      }
      await request.response.close();
    });
  });
  tearDown(() async {
    await server.close(force: true);
    await dir.delete(recursive: true);
  });
  Uri uri() => Uri.parse('http://127.0.0.1:${server.port}/update');
  test('resume appends to partial, validates and reuses complete file', () async {
    await File('${target.path}.part').writeAsBytes(payload.take(37).toList());
    expect(await downloader.download(uri: uri(), target: target,
      expectedSizeBytes: payload.length), isTrue);
    expect(await target.readAsBytes(), payload);
    expect(ranges, ['bytes=37-']);
    expect(await downloader.download(uri: uri(), target: target,
      expectedSizeBytes: payload.length), isTrue);
    expect(ranges, hasLength(1));
  });
  test('pause retains partial, complete partial handles 416', () async {
    final partial = File('${target.path}.part');
    await partial.writeAsBytes(payload.take(12).toList());
    expect(await downloader.download(uri: uri(), target: target,
      expectedSizeBytes: payload.length, shouldPause: () => true), isFalse);
    expect(await partial.length(), 12);
    expect(await target.exists(), isFalse);
    await partial.writeAsBytes(payload);
    expect(await downloader.download(uri: uri(), target: target,
      expectedSizeBytes: payload.length), isTrue);
    expect(await target.readAsBytes(), payload);
  });
  test('hash mismatch deletes invalid complete download', () async {
    await expectLater(downloader.download(uri: uri(), target: target,
      expectedSizeBytes: payload.length, expectedSha256: 'bad'), throwsFormatException);
    expect(await target.exists(), isFalse);
    expect(await File('${target.path}.part').exists(), isFalse);
  });
}
