import 'dart:async';

import '../../features/focus/domain/focus_session.dart';
import 'sync_entity_codec.dart';
import 'sync_merge_engine.dart';
import 'sync_models.dart';

/// Existing native record maintenance, with the persistence boundary injected
/// so browser and native workspaces perform the same schema upgrades.
class SyncRecordMaintenance {
  const SyncRecordMaintenance({
    required this.accountId,
    required this.deviceId,
    required this.mergeEngine,
    required this.writeRecord,
    this.settingsRecordId = 'app',
  });

  final String accountId;
  final String deviceId;
  final SyncMergeEngine mergeEngine;
  final FutureOr<void> Function(SyncRecord) writeRecord;
  final String settingsRecordId;

  Future<void> seedWorkspace({
    required Map<SyncEntityKind, Map<String, Map<String, dynamic>>> local,
    required Map<SyncEntityKind, Map<String, SyncRecord>> records,
    bool seedSettings = true,
  }) async {
    for (final kind in SyncEntityKind.values) {
      if (kind == SyncEntityKind.settings && !seedSettings) continue;
      await seedMissing(kind: kind, local: local[kind]!, records: records[kind]!);
    }
  }

  Future<void> prepareForApply({
    required Map<SyncEntityKind, Map<String, SyncRecord>> records,
    required Map<SyncEntityKind, Map<String, Map<String, dynamic>>> Function() captureLocal,
    required bool awaitingInitialRemoteWorkspace,
  }) async {
    await migrateLegacyFeatureSettings(records[SyncEntityKind.settings]!);
    if (awaitingInitialRemoteWorkspace) return;
    final local = captureLocal();
    for (final kind in SyncEntityKind.values) {
      await backfillMissingRecordFields(
        kind: kind, local: local[kind]!, records: records[kind]!,
      );
    }
    await removeSupersededLegacySettings(records[SyncEntityKind.settings]!);
  }

  Future<void> seedMissing({
    required SyncEntityKind kind,
    required Map<String, Map<String, dynamic>> local,
    required Map<String, SyncRecord> records,
  }) async {
    for (final entry in local.entries) {
      if (records.containsKey(entry.key)) continue;
      final record = SyncRecord.bootstrap(
        kind: kind,
        id: entry.key,
        values: entry.value,
        deviceId: deviceId,
      ).copyWith(accountId: accountId);
      await writeRecord(record);
      records[entry.key] = record;
    }
  }

  Future<void> backfillMissingRecordFields({
    required SyncEntityKind kind,
    required Map<String, Map<String, dynamic>> local,
    required Map<String, SyncRecord> records,
  }) async {
    for (final entry in local.entries) {
      final record = records[entry.key];
      if (record == null || record.isDeleted) continue;

      final fields = <String, SyncFieldValue>{...record.fields};
      var changed = false;
      for (final valueEntry in entry.value.entries) {
        final field = valueEntry.key;
        if (field == 'id' || fields.containsKey(field)) continue;
        fields[field] = SyncFieldValue(
          value: valueEntry.value,
          clock: SyncClock.empty().tick(deviceId),
          updatedBy: deviceId,
        );
        changed = true;
      }
      if (!changed) continue;

      final migrated = SyncRecord(
        accountId: record.accountId,
        kind: kind,
        id: record.id,
        fields: Map<String, SyncFieldValue>.unmodifiable(fields),
        operations: record.operations,
        conflicts: record.conflicts,
      );
      await writeRecord(migrated);
      records[entry.key] = migrated;
    }
  }

  Future<void> removeSupersededLegacySettings(
    Map<String, SyncRecord> records,
  ) async {
    final record = records[settingsRecordId];
    if (record == null || !record.fields.containsKey('uiStyle')) return;
    if (!record.fields.containsKey('uiTexture') &&
        !record.conflicts.containsKey('uiTexture')) {
      return;
    }

    final fields = <String, SyncFieldValue>{...record.fields}
      ..remove('uiTexture');
    final conflicts = <String, SyncConflict>{...record.conflicts}
      ..remove('uiTexture');
    final migrated = SyncRecord(
      accountId: record.accountId,
      kind: record.kind,
      id: record.id,
      fields: Map<String, SyncFieldValue>.unmodifiable(fields),
      operations: record.operations,
      conflicts: Map<String, SyncConflict>.unmodifiable(conflicts),
    );
    await writeRecord(migrated);
    records[settingsRecordId] = migrated;
  }

  Future<void> migrateLegacyFeatureSettings(
    Map<String, SyncRecord> records,
  ) async {
    final record = records[settingsRecordId];
    if (record == null) return;

    final legacy = record.fields['features']?.value;
    if (legacy is! Map) return;

    final before = mergeEngine.materialize(record);
    if (before == null) return;
    final next = <String, dynamic>{...before};
    var changed = false;

    for (final entry in legacy.entries) {
      final name = entry.key;
      final value = entry.value;
      if (name is! String || value is! bool) continue;
      final field = 'feature.$name';
      if (record.fields.containsKey(field)) continue;
      next[field] = value;
      changed = true;
    }
    if (!changed) return;

    final migrated = mergeEngine.applyLocalSnapshot(
      record: record,
      previousValues: before,
      nextValues: next,
      deviceId: deviceId,
    );
    await writeRecord(migrated);
    records[settingsRecordId] = migrated;
  }

  /// Replace only a legacy inline receipt image representation, not a user's
  /// conflicting style edit. The asset descriptor is deterministic on every
  /// device, so concurrent upgrades converge instead of inventing conflicts.
  Future<void> persistReceiptNormalization(
    Map<String, SyncRecord> records, Map<String, dynamic> localSettings,
  ) async {
    final record = records[settingsRecordId];
    if (record == null || record.conflicts.containsKey('receiptStyle')) return;
    final previous = mergeEngine.materialize(record);
    if (previous == null) return;
    final before = previous['receiptStyle'];
    final after = localSettings['receiptStyle'];
    if (before is! Map || after is! Map || syncJsonEquals(before, after)) return;
    final presets = before['presets'];
    final hasInlineImage = before['backgroundImageBase64'] != null ||
        (presets is List && presets.any((p) => p is Map && p['backgroundImageBase64'] != null));
    if (!hasInlineImage) return;
    final migrated = mergeEngine.applyLocalSnapshot(
      record: record, previousValues: previous,
      nextValues: {...previous, 'receiptStyle': after}, deviceId: deviceId,
    );
    await writeRecord(migrated);
    records[settingsRecordId] = migrated;
  }

  Future<void> persistFocusNormalization(
    Map<String, SyncRecord> records,
    Iterable<FocusSession> sessions,
  ) async {
    for (final session in sessions) {
      final record = records[session.id];
      if (record == null) continue;
      final previous = mergeEngine.materialize(record);
      if (previous == null) continue;
      final next = SyncEntityCodec.focusSessionToFields(session);
      if (syncJsonEquals(previous, next)) continue;

      final updated = mergeEngine.applyLocalSnapshot(
        record: record,
        previousValues: previous,
        nextValues: next,
        deviceId: deviceId,
      );
      await writeRecord(updated);
      records[session.id] = updated;
    }
  }

}
