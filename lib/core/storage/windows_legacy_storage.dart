import 'dart:convert';
import 'dart:io';

import 'atomic_file.dart';
import 'directory_copy.dart';

/// The previous Windows editions shared one application support directory.
/// Transfer it automatically only for a confirmed single installed edition,
/// otherwise require an explicit ownership choice. Never clone
/// the same live account/device identity into two active edition profiles.
class WindowsLegacyStorage {
  WindowsLegacyStorage({required this.legacy, required this.current});

  final Directory legacy;
  final Directory current;

  static const choiceFileName = 'windows-storage-choice-v1.txt';
  File get choiceFile => File('${current.path}/$choiceFileName');
  Directory get staging => Directory('${current.path}.migrating');
  Directory get backup => Directory('${current.path}.legacy-backup');

  Future<bool> hasData(Directory directory) async =>
      await directory.exists() &&
      !await directory.list(followLinks: false).isEmpty;

  Future<void> recoverInterruptedTransfer() async {
    if (await choiceFile.exists()) return;
    if (await backup.exists()) {
      if (await legacy.exists() || await hasData(current)) {
        throw StateError('旧数据迁移尚未确认，已保留所有数据，请勿覆盖或删除。');
      }
      await legacy.parent.create(recursive: true);
      await backup.rename(legacy.path);
    }
    if (await staging.exists()) {
      if (!await hasData(legacy)) {
        throw StateError('发现未完成的旧数据迁移，已保留迁移副本，请勿删除。');
      }
      await staging.delete(recursive: true);
    }
  }

  Future<void> keepIndependent() =>
      atomicWriteString(choiceFile, 'independent\n');

  /// Returns true only when the user must choose how to handle old data.
  Future<bool> prepare({
    required Future<bool> Function() soleInstalledEdition,
    required Future<void> Function() ensureIdle,
    required bool internal,
  }) async {
    await recoverInterruptedTransfer();
    if (await choiceFile.exists()) return false;
    if (!await hasData(legacy)) {
      await keepIndependent();
      return false;
    }
    if (await hasData(current) || !await soleInstalledEdition()) return true;
    await transfer(ensureIdle: ensureIdle, internal: internal);
    return false;
  }

  /// Stage the copy using the existing directory helper. The original becomes
  /// an inactive private backup, not a second usable device profile.
  Future<void> transfer({
    required Future<void> Function() ensureIdle,
    required bool internal,
  }) async {
    if (await hasData(current) || !await hasData(legacy) ||
        await backup.exists() || await staging.exists()) {
      throw StateError('数据目录状态已改变，不能覆盖已有数据。');
    }
    await ensureIdle();
    if (await FileSystemEntity.type(legacy.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw StateError('旧数据目录不是普通目录，请使用完整备份迁移。');
    }
    await for (final entry in legacy.list(recursive: true, followLinks: false)) {
      if (entry is Link) {
        throw StateError('旧数据中存在文件链接，请使用完整备份迁移。');
      }
    }
    await staging.create(recursive: true);
    try {
      await copyDirectoryContents(legacy, staging);
      await _rebaseLocalPaths();
      // Beta and Internal have separate release-number sequences.
      final news = File('${staging.path}/adventurer-news-last-seen-build-v1.txt');
      if (await news.exists()) {
        final seen = int.tryParse((await news.readAsString()).trim());
        if (seen != null && (internal ? seen >= 100 : seen < 100)) {
          await news.delete();
        }
      }
      await atomicWriteString(
        File('${staging.path}/$choiceFileName'), 'transferred\n',
      );
      await ensureIdle();
      if (await hasData(current)) {
        throw StateError('当前版本的数据目录已被使用，旧数据未迁移。');
      }
      if (await current.exists()) await current.delete();
      await legacy.rename(backup.path);
      try {
        await staging.rename(current.path);
      } catch (_) {
        await backup.rename(legacy.path);
        rethrow;
      }
    } finally {
      if (await staging.exists()) await staging.delete(recursive: true);
    }
  }

  String rebasePath(String path) {
    final source = legacy.absolute.path.replaceAll('\\', '/');
    final normalized = path.replaceAll('\\', '/');
    if (normalized.toLowerCase() == source.toLowerCase()) {
      return current.absolute.path;
    }
    if (!normalized.toLowerCase().startsWith('${source.toLowerCase()}/')) {
      return path;
    }
    return current.absolute.path + path.substring(source.length);
  }

  Future<void> _rebaseLocalPaths() async {
    // Only local desktop-pet and Syncthing configurations use absolute
    // managed paths. Do not rewrite workspace records or user-exported files.
    final pet = Directory('${staging.path}/desktop-pet');
    if (await pet.exists()) {
      await for (final entry in pet.list(recursive: true, followLinks: false)) {
        if (entry is! File ||
            !entry.path.replaceAll('\\', '/').endsWith('/config.json')) {
          continue;
        }
        final decoded = jsonDecode(await entry.readAsString());
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('旧桌宠设置格式无效。');
        }
        _rebasePetConfig(decoded);
        await atomicWriteString(entry, jsonEncode(decoded));
      }
    }
    final sync = File('${staging.path}/syncthing-config/config.xml');
    if (await sync.exists()) {
      String xml(String text) => text
          .replaceAll('&', '&amp;')
          .replaceAll('"', '&quot;')
          .replaceAll("'", '&apos;')
          .replaceAll('<', '&lt;')
          .replaceAll('>', '&gt;');
      final prefix = legacy.absolute.path
          .split(RegExp(r'[\\/]'))
          .map((part) => RegExp.escape(xml(part)))
          .join(r'[\\/]');
      final pattern = RegExp(
        prefix + r'''(?=[\\/"'])''',
        caseSensitive: false,
      );
      final old = await sync.readAsString();
      final updated = old.replaceAllMapped(
        pattern, (_) => xml(current.absolute.path),
      );
      await atomicWriteString(sync, updated);
    }
  }

  void _rebasePetConfig(Map<String, dynamic> config) {
    for (final key in ['imageA', 'imageB', 'bubbleImage']) {
      final value = config[key];
      if (value is String) config[key] = rebasePath(value);
    }
    final deletes = config['pendingAssetDeletes'];
    if (deletes is List) {
      config['pendingAssetDeletes'] = [
        for (final value in deletes) value is String ? rebasePath(value) : value,
      ];
    }
    final presets = config['presets'];
    if (presets is List) {
      for (final preset in presets) {
        if (preset is Map<String, dynamic>) _rebasePetConfig(preset);
      }
    }
  }
}
