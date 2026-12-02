import 'dart:io';

import 'package:cryptography/cryptography.dart';

import 'beta_update_installer.dart';

/// Original Android streaming downloader. Android, Windows and the issuer
/// differ only in their destination, user agent, copy, and install handoff.
class ResumableUpdateDownload {
  const ResumableUpdateDownload({
    required this.userAgent,
    this.integrityError = '更新包完整性校验失败，请重新下载。',
    this.httpErrorPrefix = '更新文件下载失败',
  });

  final String userAgent;
  final String integrityError;
  final String httpErrorPrefix;

  int? _contentRangeTotal(HttpHeaders headers) {
    final value = headers.value(HttpHeaders.contentRangeHeader);
    if (value == null) return null;
    final match = RegExp(r'/([0-9]+)$').firstMatch(value.trim());
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  Future<bool> matchesExpected(
    File file, {
    int? expectedSizeBytes,
    String? expectedSha256,
  }) async {
    if (!await file.exists()) return false;

    if (expectedSizeBytes != null) {
      final actualSize = await file.length();
      if (actualSize != expectedSizeBytes) return false;
    }

    if (expectedSha256 != null && expectedSha256.isNotEmpty) {
      final sink = Sha256().newHashSink();
      await for (final chunk in file.openRead()) {
        sink.add(chunk);
      }
      sink.close();
      final hash = await sink.hash();
      final actual = hash.bytes
          .map((value) => value.toRadixString(16).padLeft(2, '0'))
          .join();
      if (actual.toLowerCase() != expectedSha256.toLowerCase()) return false;
    }

    return true;
  }

  /// True when a validated file is ready to install; false when paused.
  Future<bool> download({
    required Uri uri,
    required File target,
    UpdateDownloadProgressCallback? onProgress,
    UpdateDownloadPauseCallback? shouldPause,
    int? expectedSizeBytes,
    String? expectedSha256,
  }) async {
    final partial = File('${target.path}.part');
    if (await target.exists()) {
      if (await matchesExpected(
        target,
        expectedSizeBytes: expectedSizeBytes,
        expectedSha256: expectedSha256,
      )) {
        final length = await target.length();
        onProgress?.call(length, expectedSizeBytes ?? length);
        return true;
      }
      await target.delete();
    }

    var existingBytes = await partial.exists() ? await partial.length() : 0;
    final client = HttpClient();

    try {
      final request = await client.getUrl(uri);
      request.followRedirects = true;
      request.headers
        ..set(HttpHeaders.userAgentHeader, userAgent)
        ..set(HttpHeaders.acceptHeader, 'application/octet-stream');
      if (existingBytes > 0) {
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=$existingBytes-');
      }

      final response = await request.close();

      if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable &&
          existingBytes > 0) {
        final totalBytes = _contentRangeTotal(response.headers);
        await response.drain<void>();

        if (totalBytes != null && totalBytes == existingBytes) {
          await _verifyPartial(
            partial,
            expectedSizeBytes: expectedSizeBytes,
            expectedSha256: expectedSha256,
          );
          if (await target.exists()) await target.delete();
          await partial.rename(target.path);
          onProgress?.call(existingBytes, expectedSizeBytes ?? totalBytes);
          return true;
        }

        if (await partial.exists()) await partial.delete();
        throw HttpException(
          '服务器拒绝继续当前断点，请重新点击下载。',
          uri: uri,
        );
      }

      final acceptedRange =
          existingBytes > 0 && response.statusCode == HttpStatus.partialContent;
      final acceptedFresh = response.statusCode == HttpStatus.ok;
      if (!acceptedRange && !acceptedFresh) {
        await response.drain<void>();
        throw HttpException(
          '$httpErrorPrefix：HTTP ${response.statusCode}',
          uri: uri,
        );
      }

      if (!acceptedRange) {
        existingBytes = 0;
      }

      final contentRangeTotal = _contentRangeTotal(response.headers);
      final totalBytes = expectedSizeBytes ??
          contentRangeTotal ??
          (response.contentLength > 0
              ? existingBytes + response.contentLength
              : null);
      var receivedBytes = existingBytes;
      var lastReportedAt = DateTime.fromMillisecondsSinceEpoch(0);

      final sink = partial.openWrite(
        mode: acceptedRange ? FileMode.append : FileMode.write,
      );

      try {
        onProgress?.call(receivedBytes, totalBytes);

        await for (final chunk in response) {
          if (shouldPause?.call() == true) {
            await sink.flush();
            await sink.close();
            onProgress?.call(receivedBytes, totalBytes);
            return false;
          }

          sink.add(chunk);
          receivedBytes += chunk.length;

          final now = DateTime.now();
          final shouldReport =
              totalBytes != null && receivedBytes >= totalBytes ||
              now.difference(lastReportedAt) >=
                  const Duration(milliseconds: 120);
          if (shouldReport) {
            lastReportedAt = now;
            onProgress?.call(receivedBytes, totalBytes);
          }
        }

        await sink.flush();
        await sink.close();
      } catch (_) {
        await sink.close();
        // Keep the partial file so retry/relaunch can resume.
        rethrow;
      }

      onProgress?.call(receivedBytes, totalBytes);
      if (totalBytes != null && receivedBytes < totalBytes) {
        throw HttpException(
          '更新下载提前结束，已保留断点，可继续下载。',
          uri: uri,
        );
      }

      await _verifyPartial(
        partial,
        expectedSizeBytes: expectedSizeBytes,
        expectedSha256: expectedSha256,
      );

      if (await target.exists()) await target.delete();
      await partial.rename(target.path);
    } finally {
      client.close(force: true);
    }

    return true;
  }

  Future<void> _verifyPartial(
    File partial, {
    int? expectedSizeBytes,
    String? expectedSha256,
  }) async {
    if (!await matchesExpected(
      partial,
      expectedSizeBytes: expectedSizeBytes,
      expectedSha256: expectedSha256,
    )) {
      if (await partial.exists()) await partial.delete();
      throw FormatException(integrityError);
    }
  }
}
