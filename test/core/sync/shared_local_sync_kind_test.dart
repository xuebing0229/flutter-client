import 'package:flutter_app/core/sync/sync_merge_engine.dart';
import 'package:flutter_app/core/sync/sync_models.dart';
import 'package:flutter_app/core/sync/sync_record_local_change.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('shared native and browser adapters write the same delta', () async {
    final merge = SyncMergeEngine();
    const kind = SyncEntityKind.order;
    const before = <String, Map<String, dynamic>>{
      'old': {'id': 'old', 'title': 'old'},
      'stable': {'id': 'stable', 'title': 'same'},
    };
    const after = <String, Map<String, dynamic>>{
      'new': {'id': 'new', 'title': 'new'},
      'stable': {'id': 'stable', 'title': 'same'},
    };
    final initial = {
      for (final entry in before.entries)
        entry.key: SyncRecord.bootstrap(
          kind: kind, id: entry.key, values: entry.value, deviceId: 'device',
        ).copyWith(accountId: 'account'),
    };
    final native = Map<String, SyncRecord>.of(initial);
    final web = Map<String, SyncRecord>.of(initial);
    final nativeWrites = <String>[];
    final webWrites = <String>[];
    final nativeChanged = await flushLocalSyncKind(
      accountId: 'account', deviceId: 'device', kind: kind,
      previous: before, current: after, mergeEngine: merge,
      readCurrent: (id) async => native[id],
      readBaseline: (id, _) => initial[id],
      writeRecord: (record) async {
        native[record.id] = record;
        nativeWrites.add(record.id);
      },
    );
    final webChanged = await flushLocalSyncKind(
      accountId: 'account', deviceId: 'device', kind: kind,
      previous: before, current: after, mergeEngine: merge,
      readCurrent: (id) => web[id],
      readBaseline: (_, record) => record,
      writeRecord: (record) {
        web[record.id] = record;
        webWrites.add(record.id);
      },
    );
    expect(nativeChanged, isTrue);
    expect(webChanged, isTrue);
    expect(nativeWrites, ['old', 'new']);
    expect(webWrites, nativeWrites);
    expect(merge.materialize(native['old']!), isNull);
    expect(merge.materialize(web['old']!), isNull);
    expect(merge.materialize(native['new']!), merge.materialize(web['new']!));
    expect(await flushLocalSyncKind(
      accountId: 'account', deviceId: 'device', kind: kind,
      previous: after, current: after, mergeEngine: merge,
      readCurrent: (id) => web[id],
      readBaseline: (_, record) => record,
      writeRecord: (_) => fail('unchanged records must not be written'),
    ), isFalse);
  });
}
