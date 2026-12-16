import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../build/build_channel.dart';
import 'beta_update_installer.dart';
import 'resumable_update_download.dart';

class AndroidBetaUpdateInstaller implements BetaUpdateInstaller {
  const AndroidBetaUpdateInstaller();

  static const MethodChannel _channel = MethodChannel('app.beta_update');
  static const String _userAgent = 'artist-queue-android-beta-updater';

  @override
  Future<Map<String, dynamic>> fetchLatestManifest() async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
      'fetchLatestManifest',
    );

    if (raw == null) {
      throw StateError('Native update check returned no manifest.');
    }

    return raw.map(
      (key, value) => MapEntry(key.toString(), value),
    );
  }

  Future<Directory> _updateDirectory() async {
    final support = await getApplicationSupportDirectory();
    final directory = Directory(
      '${support.path}${Platform.pathSeparator}updates',
    );
    await directory.create(recursive: true);
    return directory;
  }

  String _safeBaseName(String fileName) {
    final safe = fileName
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')
        .replaceFirst(RegExp(r'\.apk$', caseSensitive: false), '');
    return safe.isEmpty ? 'app-android-beta' : safe;
  }

  Future<File> _targetFile(String fileName) async {
    final directory = await _updateDirectory();
    return File(
      '${directory.path}${Platform.pathSeparator}'
      '${_safeBaseName(fileName)}.apk',
    );
  }

  Future<File> _partialFile(String fileName) async {
    final target = await _targetFile(fileName);
    return File('${target.path}.part');
  }

  Future<void> _cleanupStaleFiles({
    required String keepBaseName,
  }) async {
    final directory = await _updateDirectory();
    final keepApk = '${keepBaseName.toLowerCase()}.apk';
    final keepPart = '$keepApk.part';

    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.path.split(Platform.pathSeparator).last.toLowerCase();
      if (!(name.startsWith('app-beta-') || name.startsWith('app-internal-'))) continue;
      if (!(name.endsWith('.apk') || name.endsWith('.apk.part'))) continue;
      if (name == keepApk || name == keepPart) continue;
      try {
        await entity.delete();
      } catch (_) {
        // Best-effort cleanup only.
      }
    }
  }

  @override
  Future<int?> resumableBytes({required String fileName}) async {
    final partial = await _partialFile(fileName);
    if (await partial.exists()) {
      final length = await partial.length();
      if (length > 0) return length;
    }

    final target = await _targetFile(fileName);
    if (await target.exists()) {
      final length = await target.length();
      if (length > 0) return length;
    }

    return null;
  }

  Future<String> _install(File apk) async {
    final result = await _channel.invokeMethod<String>(
      'installDownloadedUpdate',
      <String, Object?>{'path': apk.path},
    );
    if (result == null) {
      throw StateError('Native update installer returned no status.');
    }
    return result;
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

    final baseName = _safeBaseName(fileName);
    final target = await _targetFile(fileName);
    await _cleanupStaleFiles(keepBaseName: baseName);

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
    return _install(target);
  }

}
