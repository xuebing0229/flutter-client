import 'dart:async';

import 'sync_merge_engine.dart';
import 'sync_models.dart';

SyncRecord? buildLocalSyncRecordChange({
  required String accountId,
  required String deviceId,
  required SyncEntityKind kind,
  required String id,
  required Map<String, dynamic>? before,
  required Map<String, dynamic>? after,
  required SyncRecord? baselineRecord,
  required SyncRecord? currentRecord,
  required SyncMergeEngine mergeEngine,
}) {
  if (syncJsonEquals(before, after)) return null;

  SyncRecord localRecord;
  if (after == null) {
    final baseRecord = baselineRecord ?? currentRecord;
    if (baseRecord == null) {
      if (before == null) return null;
      localRecord = SyncRecord.bootstrap(
        kind: kind,
        id: id,
        values: before,
        deviceId: deviceId,
      ).copyWith(accountId: accountId);
    } else {
      localRecord = baseRecord;
    }
    localRecord = mergeEngine.markDeleted(
      localRecord,
      deviceId: deviceId,
    );
  } else if (baselineRecord != null) {
    localRecord = mergeEngine.applyLocalSnapshot(
      record: baselineRecord,
      previousValues: before ?? after,
      nextValues: after,
      deviceId: deviceId,
    );
  } else if (currentRecord == null) {
    localRecord = SyncRecord.bootstrap(
      kind: kind,
      id: id,
      values: after,
      deviceId: deviceId,
    ).copyWith(accountId: accountId);
  } else {
    localRecord = mergeEngine.applyLocalSnapshot(
      record: currentRecord,
      previousValues: before ?? after,
      nextValues: after,
      deviceId: deviceId,
    );
  }

  final merged = currentRecord == null
      ? localRecord
      : mergeEngine.merge(currentRecord, localRecord);
  return merged.copyWith(accountId: accountId);
}


/// One entity-delta traversal for both persistence adapters. Native supplies
/// its last flushed baseline and reads the latest on-disk merged record;
/// browser storage supplies the in-memory record for both.
Future<bool> flushLocalSyncKind({
  required String accountId,
  required String deviceId,
  required SyncEntityKind kind,
  required Map<String, Map<String, dynamic>> previous,
  required Map<String, Map<String, dynamic>> current,
  required SyncMergeEngine mergeEngine,
  required FutureOr<SyncRecord?> Function(String id) readCurrent,
  required SyncRecord? Function(String id, SyncRecord? current) readBaseline,
  required FutureOr<void> Function(SyncRecord record) writeRecord,
}) async {
  var wrote = false;
  final ids = <String>{...previous.keys, ...current.keys};
  for (final id in ids) {
    if (syncJsonEquals(previous[id], current[id])) continue;
    final currentRecord = await readCurrent(id);
    final record = buildLocalSyncRecordChange(
      accountId: accountId,
      deviceId: deviceId,
      kind: kind,
      id: id,
      before: previous[id],
      after: current[id],
      baselineRecord: readBaseline(id, currentRecord),
      currentRecord: currentRecord,
      mergeEngine: mergeEngine,
    );
    if (record == null) continue;
    await writeRecord(record);
    wrote = true;
  }
  return wrote;
}
