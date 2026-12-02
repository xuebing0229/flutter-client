import 'dart:convert';

import '../account/account_models.dart';
import 'sync_models.dart';

List<SyncRecord> decodePortableSyncRecords({
  required String accountId,
  required Iterable<Map<String, dynamic>> records,
  required Map<SyncEntityKind, Set<String>> requiredIds,
}) {
  requireValidAccountId(accountId);
  final decoded = <SyncRecord>[];
  final identities = <String>{};
  final idsByKind = <SyncEntityKind, Set<String>>{
    for (final kind in SyncEntityKind.values) kind: <String>{},
  };

  for (final raw in records) {
    final record = SyncRecord.decode(jsonEncode(raw));
    if (record.accountId != accountId) {
      throw const FormatException('同步历史属于另一个账号，已拒绝导入。');
    }
    if (!syncRecordIdentityMatches(record)) {
      throw const FormatException('同步历史 ID 与内容身份不一致。');
    }

    final identity = '${record.kind.name}\u0000${record.id}';
    if (!identities.add(identity)) {
      throw FormatException('同步历史存在重复记录：${record.kind.name}/${record.id}');
    }

    decoded.add(record);
    idsByKind[record.kind]!.add(record.id);
  }

  for (final entry in requiredIds.entries) {
    final present = idsByKind[entry.key] ?? const <String>{};
    final missing = entry.value.difference(present);
    if (missing.isNotEmpty) {
      throw FormatException(
        '同步历史不完整：${entry.key.name} 缺少 '
        '${missing.take(3).join(', ')}'
        '${missing.length > 3 ? ' 等 ${missing.length} 条' : ''}',
      );
    }
  }

  return decoded;
}

bool syncRecordIdentityMatches(SyncRecord record) {
  final embeddedId = record.fields['id']?.value;
  return embeddedId is String && embeddedId == record.id;
}


/// Stable record ordering for native and browser portable workspace exports.
List<Map<String, dynamic>> encodePortableSyncRecords(
  Map<SyncEntityKind, Map<String, SyncRecord>> recordsByKind,
) {
    final result = <Map<String, dynamic>>[];
    for (final kind in SyncEntityKind.values) {
      final records = recordsByKind[kind]!;
      final ids = records.keys.toList()..sort();
      for (final id in ids) {
        result.add(Map<String, dynamic>.from(records[id]!.toJson()));
      }
    }
    return result;
  }
