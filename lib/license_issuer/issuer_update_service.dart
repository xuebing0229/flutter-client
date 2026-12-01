import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../core/update/resumable_update_download.dart';

class IssuerReleaseInfo {
  const IssuerReleaseInfo({
    required this.version,
    required this.build,
    required this.downloadUri,
    this.sizeBytes,
    this.sha256,
  });

  final String version;
  final int build;
  final Uri downloadUri;
  final int? sizeBytes;
  final String? sha256;
}

typedef IssuerUpdateProgress = void Function(int received, int? total);

class IssuerUpdateService {
  const IssuerUpdateService();

  static final Uri _releasesUri = Uri.parse(
    'https://api.github.com/repos/xuebing0229/release-files/releases?per_page=50',
  );
  static const MethodChannel _installChannel =
      MethodChannel('app.issuer_update');
  static const String _userAgent = 'adventurers-guild-license-issuer';

  Future<int> currentBuild() async {
    final info = await PackageInfo.fromPlatform();
    return int.tryParse(info.buildNumber) ?? 0;
  }

  Future<IssuerReleaseInfo?> fetchLatest() async {
    final json = await _fetchJsonList(_releasesUri);
    IssuerReleaseInfo? best;
    var bestRun = -1;

    for (final raw in json) {
      if (raw is! Map) continue;
      final release =
          raw.map((key, value) => MapEntry(key.toString(), value));
      if (release['draft'] == true) continue;

      final tag = release['tag_name'];
      if (tag is! String) continue;
      final match = RegExp(
        r'^issuer-v(.+)\+(\d+)-run(\d+)$',
        caseSensitive: false,
      ).firstMatch(tag);
      if (match == null) continue;

      final version = match.group(1)!;
      final build = int.tryParse(match.group(2)!);
      final run = int.tryParse(match.group(3)!);
      if (build == null || run == null) continue;

      Uri? downloadUri;
      int? sizeBytes;
      String? sha256;
      final assets = release['assets'];
      if (assets is List) {
        for (final rawAsset in assets) {
          if (rawAsset is! Map || rawAsset['name'] != 'app-license-issuer.apk') {
            continue;
          }
          final url = rawAsset['browser_download_url'];
          if (url is String && url.isNotEmpty) {
            downloadUri = Uri.tryParse(url);
          }
          final size = rawAsset['size'];
          if (size is int && size > 0) sizeBytes = size;
          final digest = rawAsset['digest'];
          if (digest is String &&
              digest.toLowerCase().startsWith('sha256:')) {
            sha256 = digest.substring('sha256:'.length).toLowerCase();
          }
          break;
        }
      }

      if (downloadUri == null ||
          downloadUri.scheme != 'https' ||
          downloadUri.host.toLowerCase() != 'github.com') {
        continue;
      }

      final candidate = IssuerReleaseInfo(
        version: version,
        build: build,
        downloadUri: downloadUri,
        sizeBytes: sizeBytes,
        sha256: sha256,
      );
      if (best == null ||
          candidate.build > best.build ||
          (candidate.build == best.build && run > bestRun)) {
        best = candidate;
        bestRun = run;
      }
    }

    return best;
  }

  Future<Directory> _updateDirectory() async {
    final support = await getApplicationSupportDirectory();
    final directory = Directory(
      '${support.path}${Platform.pathSeparator}issuer-updates',
    );
    await directory.create(recursive: true);
    return directory;
  }

  Future<File> _targetFile(IssuerReleaseInfo release) async {
    final directory = await _updateDirectory();
    return File(
      '${directory.path}${Platform.pathSeparator}'
      'issuer-${release.build}.apk',
    );
  }

  Future<File> _partialFile(IssuerReleaseInfo release) async {
    final target = await _targetFile(release);
    return File('${target.path}.part');
  }

  Future<void> _cleanupStaleFiles({
    required IssuerReleaseInfo keep,
  }) async {
    final directory = await _updateDirectory();
    final keepApk = 'issuer-${keep.build}.apk'.toLowerCase();
    final keepPart = '$keepApk.part';

    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.path.split(Platform.pathSeparator).last.toLowerCase();
      if (!name.startsWith('issuer-')) continue;
      if (!(name.endsWith('.apk') || name.endsWith('.apk.part'))) continue;
      if (name == keepApk || name == keepPart) continue;
      try {
        await entity.delete();
      } catch (_) {
        // Best-effort cleanup only.
      }
    }
  }

  Future<int?> resumableBytes(IssuerReleaseInfo release) async {
    final partial = await _partialFile(release);
    if (await partial.exists()) {
      final length = await partial.length();
      if (length > 0) return length;
    }

    final target = await _targetFile(release);
    if (await target.exists()) {
      final length = await target.length();
      if (length > 0) return length;
    }

    return null;
  }

  Future<String> downloadAndInstall(
    IssuerReleaseInfo release, {
    IssuerUpdateProgress? onProgress,
  }) async {
    if (release.downloadUri.scheme != 'https' ||
        release.downloadUri.host.toLowerCase() != 'github.com') {
      throw const FormatException('发码器只能从 GitHub Releases 下载更新。');
    }

    final target = await _targetFile(release);
    await _cleanupStaleFiles(keep: release);

    final completed = await const ResumableUpdateDownload(
      userAgent: _userAgent,
      integrityError: '发码器更新包完整性校验失败，请重新下载。',
      httpErrorPrefix: '发码器更新下载失败',
    ).download(
      uri: release.downloadUri,
      target: target,
      onProgress: onProgress,
      expectedSizeBytes: release.sizeBytes,
      expectedSha256: release.sha256,
    );
    if (!completed) return 'paused';
    return _install(target);
  }

  Future<String> _install(File apk) async {
    final result = await _installChannel.invokeMethod<String>(
      'installDownloadedUpdate',
      <String, Object?>{'path': apk.path},
    );
    if (result == null) {
      throw StateError('系统没有返回安装状态。');
    }
    return result;
  }

  Future<List<dynamic>> _fetchJsonList(Uri uri) async {
    // Match the Android Beta updater: prefer the platform HTTPS stack for
    // update metadata. Some VPN/proxy routes break Dart TLS handshakes while
    // Android's native connection still succeeds.
    if (Platform.isAndroid) {
      try {
        final body =
            await _installChannel.invokeMethod<String>('fetchIssuerReleases');
        if (body == null || body.isEmpty) {
          throw const FormatException('发码器更新信息为空。');
        }
        final decoded = jsonDecode(body);
        if (decoded is! List) {
          throw const FormatException('发码器更新信息格式无效。');
        }
        return decoded;
      } on MissingPluginException {
        // Development/test fallback below.
      } on PlatformException catch (error) {
        // Try the Dart route once as a secondary path before reporting the
        // native failure. This keeps update checks tolerant of stack-specific
        // network quirks without retry loops.
        try {
          return await _fetchJsonListWithDart(uri);
        } catch (_) {
          final message = error.message?.trim();
          throw StateError(
            message == null || message.isEmpty
                ? '无法连接 GitHub 更新服务，请切换网络或检查代理后重试。'
                : '无法连接 GitHub 更新服务：$message',
          );
        }
      }
    }

    return _fetchJsonListWithDart(uri);
  }

  Future<List<dynamic>> _fetchJsonListWithDart(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..idleTimeout = const Duration(seconds: 10);
    try {
      final request = await client.getUrl(uri);
      request.headers
        ..set(HttpHeaders.userAgentHeader, _userAgent)
        ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
        ..set('X-GitHub-Api-Version', '2022-11-28');
      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          '检查发码器更新失败：HTTP ${response.statusCode}',
          uri: uri,
        );
      }
      final decoded = jsonDecode(body);
      if (decoded is! List) {
        throw const FormatException('发码器更新信息格式无效。');
      }
      return decoded;
    } on HandshakeException {
      throw StateError(
        '与 GitHub 更新服务建立安全连接失败，请切换网络或检查代理后重试。',
      );
    } finally {
      client.close(force: true);
    }
  }

}
