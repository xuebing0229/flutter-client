import 'dart:convert';
import 'dart:typed_data';

import '../../features/orders/data/order_reference_image_store.dart';
import '../portability/backup_asset_rules.dart';

/// The existing native manifest is also stored by browsers. They do not
/// instantiate the desktop-pet runtime, only relay and back up its data.
class DesktopPetManifest {
  const DesktopPetManifest(this.accountId, this.assets);

  static const path = 'auxiliary/desktop-pet/manifest.json';
  final String accountId;
  final OrderReferenceImageStore assets;

  Future<Map<String, dynamic>?> read() async {
    final bytes = await assets.readAssetBytes(accountId: accountId, relativePath: path);
    if (bytes == null) return null;
    return decode(jsonDecode(utf8.decode(bytes)));
  }

  static Map<String, dynamic> decode(Object? raw) {
    if (raw is! Map) throw const FormatException('桌宠设置格式无效。');
    BackupAssetRules.desktopPetAssetPaths(raw, strict: true);
    return raw.map((key, value) => MapEntry(key.toString(), value));
  }

  static DateTime revision(Map<String, dynamic> manifest) {
    final value = manifest['syncRevision'];
    return value is String
        ? DateTime.parse(value).toUtc()
        : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  }

  static Uint8List encode(Map<String, dynamic> manifest) =>
      Uint8List.fromList(utf8.encode(jsonEncode(manifest)));

  Future<void> merge(Object? raw) async {
    final incoming = decode(raw);
    final current = await read();
    if (current != null && !revision(incoming).isAfter(revision(current))) return;
    await assets.writeAssetBytes(
      accountId: accountId, relativePath: path, bytes: encode(incoming),
    );
  }
}
