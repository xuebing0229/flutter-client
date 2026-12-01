import 'package:flutter_app/core/sync/sync_merge_engine.dart';
import 'package:flutter_app/core/sync/sync_models.dart';
import 'package:flutter_app/core/sync/sync_record_maintenance.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<SyncEntityKind, Map<String, SyncRecord>> emptyRecords() => {
    for (final kind in SyncEntityKind.values) kind: <String, SyncRecord>{},
  };
  Map<SyncEntityKind, Map<String, Map<String, dynamic>>> emptyLocal() => {
    for (final kind in SyncEntityKind.values) kind: <String, Map<String, dynamic>>{},
  };

  test('native maintenance migrates legacy settings without replacing newer fields', () async {
    final records = emptyRecords();
    final settings = records[SyncEntityKind.settings]!;
    settings['app'] = SyncRecord.bootstrap(
      kind: SyncEntityKind.settings, id: 'app', deviceId: 'old',
      values: {
        'id': 'app', 'features': {'orders': true, 'products': false},
        'feature.orders': false, 'uiTexture': 'paper', 'uiStyle': 'classic',
      },
    ).copyWith(accountId: 'account');
    final local = emptyLocal();
    local[SyncEntityKind.settings]!['app'] = {
      'id': 'app', 'feature.orders': true, 'feature.products': true,
      'themeMode': 'system',
    };
    final writes = <SyncRecord>[];
    final merge = SyncMergeEngine();
    final maintenance = SyncRecordMaintenance(
      accountId: 'account', deviceId: 'local', mergeEngine: merge,
      writeRecord: writes.add,
    );
    await maintenance.prepareForApply(
      records: records, captureLocal: () => local,
      awaitingInitialRemoteWorkspace: false,
    );
    final updated = settings['app']!;
    expect(updated.fields['feature.orders']?.value, isFalse);
    expect(updated.fields['feature.products']?.value, isFalse);
    expect(updated.fields['themeMode']?.value, 'system');
    expect(updated.fields.containsKey('uiTexture'), isFalse);
    expect(writes, isNotEmpty);
  });

  test('newly joined workspace never backfills placeholder local defaults', () async {
    final records = emptyRecords();
    records[SyncEntityKind.settings]!['app'] = SyncRecord.bootstrap(
      kind: SyncEntityKind.settings, id: 'app', deviceId: 'remote',
      values: {'id': 'app', 'uiStyle': 'classic'},
    ).copyWith(accountId: 'account');
    final maintenance = SyncRecordMaintenance(
      accountId: 'account', deviceId: 'local', mergeEngine: SyncMergeEngine(),
      writeRecord: (_) => fail('placeholder must not be written'),
    );
    final original = records[SyncEntityKind.settings]!['app'];
    await maintenance.prepareForApply(
      records: records,
      captureLocal: () => throw StateError('must not read placeholder'),
      awaitingInitialRemoteWorkspace: true,
    );
    expect(records[SyncEntityKind.settings]!['app'], same(original));
  });

  test('shared seeding binds records to account and preserves existing tombstones', () async {
    final records = emptyRecords();
    final local = emptyLocal();
    local[SyncEntityKind.order]!['one'] = {'id': 'one'};
    local[SyncEntityKind.settings]!['app'] = {'id': 'app'};
    final writes = <SyncRecord>[];
    final merge = SyncMergeEngine();
    final maintenance = SyncRecordMaintenance(
      accountId: 'account', deviceId: 'local', mergeEngine: merge,
      writeRecord: writes.add,
    );
    await maintenance.seedWorkspace(local: local, records: records, seedSettings: false);
    expect(records[SyncEntityKind.settings], isEmpty);
    final order = records[SyncEntityKind.order]!['one']!;
    expect(order.accountId, 'account');
    records[SyncEntityKind.order]!['one'] = merge.markDeleted(order, deviceId: 'local');
    await maintenance.seedWorkspace(local: local, records: records, seedSettings: false);
    expect(records[SyncEntityKind.order]!['one']!.isDeleted, isTrue);
    expect(writes, hasLength(1));
  });
}
