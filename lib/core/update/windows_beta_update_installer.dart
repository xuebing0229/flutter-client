import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../build/build_channel.dart';
import 'beta_update_installer.dart';
import 'resumable_update_download.dart';
import 'windows_self_update_launcher.dart';

class WindowsBetaUpdateInstaller implements BetaUpdateInstaller {
  const WindowsBetaUpdateInstaller();

  static final Uri _staticManifestUri = Uri.parse(
    'https://github.com/xuebing0229/release-files/releases/latest/download/app-beta-latest.json',
  );
  static final Uri _releaseApiUri = Uri.parse(
    'https://api.github.com/repos/xuebing0229/release-files/releases/latest',
  );
  static final Uri _internalManifestUri = Uri.parse(
    'https://guild-download.apixb.top/version.json',
  );
  static const String _userAgent = 'adventurers-guild-windows-updater';

  @override
  Future<Map<String, dynamic>> fetchLatestManifest() async {
    if (isInternalBuild) return _fetchInternalManifest();
    try {
      // The Releases API reflects a newly published build immediately, while
      // the /releases/latest/download redirect may briefly keep pointing at
      // the previous release.
      return await _fetchReleaseApiManifest();
    } catch (_) {
      // Keep the static manifest as a fallback for transient API failures.
    }

    final json = await _fetchJson(_staticManifestUri);
    final normalized = _normalizeStaticManifest(json);
    if (normalized != null) return normalized;
    throw const FormatException('无法读取最新 Beta 更新信息。');
  }

  Future<Map<String, dynamic>> _fetchInternalManifest() async {
    final json = await _fetchJson(_internalManifestUri);
    if (json['schema'] != 1 ||
        json['published'] != true ||
        json['channel'] != 'internal' ||
        json['version'] is! String ||
        (json['version'] as String).isEmpty ||
        json['build'] is! int ||
        (json['build'] as int) < 0 ||
        json['download_url'] is! String ||
        (json['download_url'] as String).isEmpty) {
      throw const FormatException('无法读取最新内测版更新信息。');
    }
    final downloadUrl = json['windows_download_url'];
    if (downloadUrl is! String || downloadUrl.isEmpty) {
      throw const FormatException('内测版缺少 Windows 安装包地址。');
    }
    return <String, dynamic>{
      ...json,
      'download_url': downloadUrl,
      if (json['windows_size_bytes'] is int)
        'size_bytes': json['windows_size_bytes'],
      if (json['windows_sha256'] is String)
        'sha256': json['windows_sha256'],
    };
  }

  Map<String, dynamic>? _normalizeStaticManifest(
    Map<String, dynamic> json,
  ) {
    final schema = json['schema'];
    final published = json['published'];
    final channel = json['channel'];
    final version = json['version'];
    final build = json['build'];
    final windowsDownload = json['windows_download_url'];
    final windowsSize = json['windows_size_bytes'];
    final windowsSha256 = json['windows_sha256'];
    final notes = json['notes'];

    if (schema != 1 ||
        published != true ||
        channel != 'beta' ||
        version is! String ||
        version.isEmpty ||
        build is! int ||
        build < 0 ||
        windowsDownload is! String ||
        windowsDownload.isEmpty) {
      return null;
    }

    return <String, dynamic>{
      'schema': 1,
      'channel': 'beta',
      'version': version,
      'build': build,
      'published': true,
      'download_url': windowsDownload,
      if (windowsSize is int && windowsSize > 0) 'size_bytes': windowsSize,
      if (windowsSha256 is String && windowsSha256.isNotEmpty)
        'sha256': windowsSha256,
      'notes': notes is String ? notes : '',
    };
  }

  Future<Map<String, dynamic>> _fetchReleaseApiManifest() async {
    final json = await _fetchJson(
      _releaseApiUri,
      accept: 'application/vnd.github+json',
    );

    if (json['draft'] == true) {
      throw const FormatException('最新 Beta Release 仍是草稿。');
    }

    final tag = json['tag_name'];
    if (tag is! String) {
      throw const FormatException('最新 Beta Release 标签无效。');
    }

    final match = RegExp(
      r'^beta-v(.+)\+(\d+)-run\d+$',
      caseSensitive: false,
    ).firstMatch(tag);
    if (match == null) {
      throw const FormatException('最新 Beta Release 标签格式无效。');
    }

    final version = match.group(1)!;
    final build = int.tryParse(match.group(2)!);
    if (build == null) {
      throw const FormatException('最新 Beta Release 构建号无效。');
    }

    String? downloadUrl;
    int? sizeBytes;
    String? sha256;
    final assets = json['assets'];
    if (assets is List) {
      for (final rawAsset in assets) {
        if (rawAsset is! Map) continue;
        if (rawAsset['name'] != 'app-windows-beta.zip') continue;
        final rawUrl = rawAsset['browser_download_url'];
        if (rawUrl is String && rawUrl.isNotEmpty) {
          downloadUrl = rawUrl;
          final rawSize = rawAsset['size'];
          if (rawSize is int && rawSize > 0) sizeBytes = rawSize;
          final rawDigest = rawAsset['digest'];
          if (rawDigest is String &&
              rawDigest.toLowerCase().startsWith('sha256:')) {
            sha256 = rawDigest.substring('sha256:'.length);
          }
          break;
        }
      }
    }

    if (downloadUrl == null) {
      throw const FormatException(
        '最新 Beta Release 没有 app-windows-beta.zip。',
      );
    }

    return <String, dynamic>{
      'schema': 1,
      'channel': 'beta',
      'version': version,
      'build': build,
      'published': true,
      'download_url': downloadUrl,
      if (sizeBytes != null) 'size_bytes': sizeBytes,
      if (sha256 != null) 'sha256': sha256,
      'notes': json['body'] is String ? json['body'] : '',
    };
  }

  Future<Map<String, dynamic>> _fetchJson(
    Uri uri, {
    String accept = 'application/json',
  }) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(uri);
      request.followRedirects = true;
      request.headers
        ..set(HttpHeaders.userAgentHeader, _userAgent)
        ..set(HttpHeaders.acceptHeader, accept)
        ..set(HttpHeaders.cacheControlHeader, 'no-cache');
      if (uri.host == 'api.github.com') {
        request.headers.set('X-GitHub-Api-Version', '2022-11-28');
      }

      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          '更新地址返回 HTTP ${response.statusCode}',
          uri: uri,
        );
      }

      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        throw const FormatException('更新信息不是 JSON 对象。');
      }
      return decoded.map(
        (key, value) => MapEntry(key.toString(), value),
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _cleanupStaleUpdateFiles(
    Directory directory, {
    required String keepBaseName,
  }) async {
    if (!await directory.exists()) return;

    final keepZip = '${keepBaseName.toLowerCase()}.zip';
    final keepPart = '$keepZip.part';

    await for (final entity in directory.list(followLinks: false)) {
      final name = entity.path.split(Platform.pathSeparator).last.toLowerCase();

      try {
        if (entity is File &&
            (name.startsWith('app-beta-') || name.startsWith('app-internal-')) &&
            (name.endsWith('.zip') || name.endsWith('.zip.part')) &&
            name != keepZip &&
            name != keepPart) {
          await entity.delete();
        } else if (entity is Directory &&
            (name.startsWith('stage-') || name.startsWith('backup-'))) {
          await entity.delete(recursive: true);
        }
      } catch (_) {
        // Cleanup is best-effort. A stale file must not block a new update.
      }
    }
  }

  Future<File?> _partialFileFor(String fileName) async {
    final downloads = await getDownloadsDirectory();
    if (downloads == null) return null;

    final updateDirectory = Directory(
      '${downloads.path}${Platform.pathSeparator}AdventurersGuild'
      '${Platform.pathSeparator}updates'
      '${Platform.pathSeparator}${isInternalBuild ? 'internal' : 'beta'}',
    );
    final safeBaseName = fileName
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')
        .replaceFirst(RegExp(r'\.zip$', caseSensitive: false), '');
    final baseName = safeBaseName.isEmpty ? 'app-windows-beta' : safeBaseName;
    return File(
      '${updateDirectory.path}${Platform.pathSeparator}$baseName.zip.part',
    );
  }

  @override
  Future<int?> resumableBytes({required String fileName}) async {
    final partial = await _partialFileFor(fileName);
    if (partial == null || !await partial.exists()) return null;
    final length = await partial.length();
    return length > 0 ? length : null;
  }

  @override
  Future<String> downloadAndInstall({
    required Uri uri,
    required String fileName,
    UpdateDownloadProgressCallback? onProgress,
    UpdateDownloadPauseCallback? shouldPause,
    int? expectedSizeBytes,
    String? expectedSha256,
  }) async {
    if (uri.scheme != 'https' ||
        uri.host.toLowerCase() !=
            (isInternalBuild ? 'guild-download.apixb.top' : 'github.com')) {
      throw const FormatException('更新包下载地址不受信任。');
    }

    final downloads = await getDownloadsDirectory();
    if (downloads == null) {
      throw StateError('无法获取 Windows 下载目录。');
    }

    final updateDirectory = Directory(
      '${downloads.path}${Platform.pathSeparator}AdventurersGuild'
      '${Platform.pathSeparator}updates'
      '${Platform.pathSeparator}${isInternalBuild ? 'internal' : 'beta'}',
    );
    await updateDirectory.create(recursive: true);

    final safeBaseName = fileName
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')
        .replaceFirst(RegExp(r'\.zip$', caseSensitive: false), '');
    final baseName = safeBaseName.isEmpty ? 'app-windows-beta' : safeBaseName;
    final target = File(
      '${updateDirectory.path}${Platform.pathSeparator}$baseName.zip',
    );

    await _cleanupStaleUpdateFiles(
      updateDirectory,
      keepBaseName: baseName,
    );

    final completed = await const ResumableUpdateDownload(
      userAgent: _userAgent,
    ).download(
      uri: uri,
      target: target,
      onProgress: onProgress,
      shouldPause: shouldPause,
      expectedSizeBytes: expectedSizeBytes,
      expectedSha256: expectedSha256,
    );
    if (!completed) return 'paused';
    return const WindowsSelfUpdateLauncher().launch(archive: target);
  }

}
