import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../features/focus/state/focus_store.dart';
import '../../features/orders/data/node_presets.dart';
import '../../features/orders/state/order_store.dart';
import '../../features/products/state/product_store.dart';
import 'sync_merge_engine.dart';
import 'sync_models.dart';
import 'portable_sync_record_codec.dart';
import 'sync_record_local_change.dart';
import 'sync_entity_codec.dart';
import 'sync_coordinator_view.dart';
import 'sync_workspace_engine.dart';
import 'sync_operation_queue.dart';
import 'sync_record_maintenance.dart';
import 'workspace_restore_transaction.dart';
import '../portability/app_backup_data.dart';
import 'portable_sync_workspace_validator.dart';
import '../web/web_platform_bridge.dart';

/// Browser-side CRDT coordinator.
///
/// It uses the same SyncRecord/SyncMergeEngine format as Android and Windows,
/// but persists the record graph in browser storage instead of a Syncthing
/// directory. A transport can exchange the portable records without changing
/// merge semantics.
class SyncCoordinator extends ChangeNotifier implements SyncCoordinatorView {
  SyncCoordinator.web({
    required this.accountId,
    required this.deviceId,
    required this.orderStore,
    required this.productStore,
    required this.nodePresetStore,
    required this.focusStore,
    required this.captureSettings,
    required this.applySettings,
    SyncMergeEngine? mergeEngine,
  }) : _mergeEngine = mergeEngine ?? SyncMergeEngine() {
    _workspaceEngine = SyncWorkspaceEngine(
      orderStore: orderStore,
      productStore: productStore,
      nodePresetStore: nodePresetStore,
      focusStore: focusStore,
      captureSettings: captureSettings,
      applySettings: applySettings,
      mergeEngine: _mergeEngine,
      settingsRecordId: settingsRecordId,
    );
  }

  static const String settingsRecordId = 'app';

  final String accountId;
  final String deviceId;
  final OrderStore orderStore;
  final ProductStore productStore;
  final NodePresetStore nodePresetStore;
  final FocusStore focusStore;
  final SyncSettingsCapture captureSettings;
  final SyncSettingsApply applySettings;
  final SyncMergeEngine _mergeEngine;
  late final SyncWorkspaceEngine _workspaceEngine;

  final Map<SyncEntityKind, Map<String, SyncRecord>> _records = {
    for (final kind in SyncEntityKind.values) kind: <String, SyncRecord>{},
  };
  Map<SyncEntityKind, Map<String, Map<String, dynamic>>> _lastEntityValues = {
    for (final kind in SyncEntityKind.values)
      kind: <String, Map<String, dynamic>>{},
  };

  final Map<SyncEntityKind, Map<String, SyncRecord>> _lastFlushedRecords = {
    for (final kind in SyncEntityKind.values) kind: <String, SyncRecord>{},
  };

  void _rememberRecordBaselines() {
    for (final kind in SyncEntityKind.values) {
      _lastFlushedRecords[kind] = Map<String, SyncRecord>.of(_records[kind]!);
    }
  }

  void _schedulePendingLocalChanges() {
    if (!syncJsonEquals(_lastEntityValues, _workspaceEngine.captureEntities())) {
      _onLocalChanged();
    }
  }

  List<Map<String, dynamic>>? _pendingRestore;
  List<SyncConflictView> _conflicts = const <SyncConflictView>[];
  Timer? _changeDebounce;
  final SyncOperationQueue _operationQueue = SyncOperationQueue();
  bool _initialized = false;
  bool _disposed = false;
  bool _applyingRemote = false;
  bool _awaitingInitialRemoteWorkspace = false;
  bool _syncBusy = false;
  bool _syncPaused = false;
  String get _pauseKey => 'adventurers-guild.web.sync-paused.v1.$accountId';

  Future<void> setSyncPaused(bool value) async {
    webStorageSet(_pauseKey, value ? '1' : '0');
    _syncPaused = value;
    if (!_disposed) notifyListeners();
  }
  String? _lastError;
  DateTime? _lastSuccessfulSyncAt;

  String get _storageKey =>
      'adventurers-guild.web.sync-records.v1.$accountId';

  bool get initialized => _initialized;
  bool get syncBusy => _syncBusy;
  bool get syncPaused => _syncPaused;
  bool get awaitingInitialRemoteWorkspace => _awaitingInitialRemoteWorkspace;
  int get conflictCount => _conflicts.length;
  String? get lastError => _lastError;
  DateTime? get lastSuccessfulSyncAt => _lastSuccessfulSyncAt;
  List<SyncConflictView> get conflicts =>
      List<SyncConflictView>.unmodifiable(_conflicts);

  @override
  Set<String> get conflictedOrderIds => <String>{
    for (final item in _conflicts)
      if (item.kind == SyncEntityKind.order) item.recordId,
  };

  @override
  Set<String> get conflictedProductIds => <String>{
    for (final item in _conflicts)
      if (item.kind == SyncEntityKind.product) item.recordId,
  };

  List<Map<String, dynamic>> get portableRecordsSnapshot =>
      encodePortableSyncRecords(_records);

  void restorePortableRecords(Iterable<Map<String, dynamic>> records) {
    if (_initialized || _disposed) return;
    _pendingRestore = <Map<String, dynamic>>[
      for (final record in records) Map<String, dynamic>.from(record),
    ];
  }

  SyncRecordMaintenance get _recordMaintenance => SyncRecordMaintenance(
    accountId: accountId, deviceId: deviceId, mergeEngine: _mergeEngine,
    settingsRecordId: settingsRecordId,
    writeRecord: (record) {
      _records[record.kind]![record.id] = record;
    },
  );

  Future<void> initialize({
    bool seedLocalWorkspace = true,
    bool seedLocalSettings = true,
  }) async {
    if (_initialized || _disposed) return;

    try {
      // Match the native bootstrap-only handoff: a newly joined device must
      // first adopt the existing workspace instead of publishing its defaults
      // as a concurrent edit. Any browser history written while the workspace
      // was still only a bootstrap placeholder is therefore disposable.
      _syncPaused = webStorageGet(_pauseKey) == '1';
      _awaitingInitialRemoteWorkspace = !seedLocalWorkspace;
      if (_awaitingInitialRemoteWorkspace) {
        for (final kind in SyncEntityKind.values) {
          _records[kind]!.clear();
        }
        webStorageRemove(_storageKey);
      } else {
        _loadStoredRecords();
      }

      final pending = _pendingRestore;
      if (pending != null) {
        _mergeDecodedRecords(pending);
        if (_records.values.any((records) => records.isNotEmpty)) {
          _awaitingInitialRemoteWorkspace = false;
        }
      }

      if (!_awaitingInitialRemoteWorkspace) {
        await _recordMaintenance.seedWorkspace(
          local: _workspaceEngine.captureEntities(), records: _records,
          seedSettings: seedLocalSettings,
        );
      }

      _initialized = true;
      await _applyAllRecords(preserveLocal: false);
      if (_lastError != null) throw StateError(_lastError!);
      if (_awaitingInitialRemoteWorkspace &&
          hasInitialRemoteWorkspaceBaseline(
            _records,
            settingsRecordId: settingsRecordId,
          )) {
        _awaitingInitialRemoteWorkspace = false;
      }
      _rebuildConflicts();
      _persistRecords();

      orderStore.addListener(_onLocalChanged);
      productStore.addListener(_onLocalChanged);
      nodePresetStore.addListener(_onLocalChanged);
      focusStore.addListener(_onLocalChanged);
      _lastError = null;
    } catch (error) {
      _initialized = false;
      _lastError = '网页同步历史初始化失败：$error';
    }
    if (!_disposed) notifyListeners();
  }

  void _loadStoredRecords() {
    final source = webStorageGet(_storageKey);
    if (source == null || source.trim().isEmpty) return;
    final decoded = jsonDecode(source);
    if (decoded is! Map || decoded['schema'] != 1) {
      throw const FormatException('本地同步历史格式无效。');
    }
    final list = decoded['records'];
    if (list is! List || list.any((item) => item is! Map)) {
      throw const FormatException('本地同步历史记录格式无效。');
    }
    _mergeDecodedRecords(
      <Map<String, dynamic>>[
        for (final item in list)
          if (item is Map)
            item.map((key, value) => MapEntry(key.toString(), value)),
      ],
    );
  }

  void _mergeDecodedRecords(Iterable<Map<String, dynamic>> rawRecords) {
    for (final raw in rawRecords) {
      final incoming = SyncRecord.decode(jsonEncode(raw));
      if (incoming.accountId != null && incoming.accountId != accountId) {
        throw const FormatException('同步记录属于另一个账号');
      }
      if (!syncRecordIdentityMatches(incoming)) {
        throw const FormatException('同步记录身份不一致');
      }
      final bound = incoming.copyWith(accountId: accountId);
      final current = _records[bound.kind]![bound.id];
      _records[bound.kind]![bound.id] =
          current == null ? bound : _mergeEngine.merge(current, bound);
    }
  }

  void _persistRecords() {
    if (_disposed) return;
    webStorageSet(
      _storageKey,
      jsonEncode(<String, dynamic>{
        'schema': 1,
        'records': portableRecordsSnapshot,
      }),
    );
  }

  void _onLocalChanged() {
    if (!_initialized ||
        _disposed ||
        _applyingRemote ||
        _awaitingInitialRemoteWorkspace) {
      return;
    }
    _changeDebounce?.cancel();
    _changeDebounce = Timer(
      const Duration(milliseconds: 180),
      () => unawaited(flushNow()),
    );
  }

  void notifySettingsChanged() => _onLocalChanged();

  @override
  Future<void> flushNow() async {
    if (!_initialized ||
        _disposed ||
        _awaitingInitialRemoteWorkspace) {
      return;
    }
    _changeDebounce?.cancel();
    await _enqueue(_flushLocalChanges);
  }

  Future<List<Map<String, dynamic>>> exportPeerRecords() => _enqueue(() async {
    if (!_initialized) throw StateError('网页同步历史尚未准备好');
    _changeDebounce?.cancel();
    // An incoming record can be durable even when applying it to the
    // workspace failed. Retry the apply before advertising its fingerprint.
    if (_lastError != null) {
      _lastError = null;
      _applyingRemote = true;
      try {
        await _applyAllRecords();
      } finally {
        _applyingRemote = false;
      }
      _rebuildConflicts();
      _persistRecords();
      if (_lastError != null) throw StateError(_lastError!);
    }
    await _flushLocalChanges();
    return portableRecordsSnapshot;
  });

  /// Replaces browser sync history after an explicit full-backup restore.
  ///
  /// Old backups may not contain CRDT history. In that case the newly restored
  /// workspace is bootstrapped as the fresh baseline instead of letting stale
  /// browser records overwrite it on the next online sync.
  Future<void> replacePortableRecordsForCurrentWorkspace(
    List<Map<String, dynamic>>? incoming,
  ) async {
    if (!_initialized || _disposed) return;
    await _enqueue(() async => _replaceRecordsFromWorkspace(incoming));
  }

  Future<void> _replaceRecordsFromWorkspace(List<Map<String, dynamic>>? incoming) async {
    _awaitingInitialRemoteWorkspace = false;
    for (final kind in SyncEntityKind.values) {
      _records[kind]!.clear();
    }

    if (incoming != null) {
      _mergeDecodedRecords(incoming);
    }

    final current = _workspaceEngine.captureEntities();
    await _recordMaintenance.seedWorkspace(local: current, records: _records);
    await _recordMaintenance.persistReceiptNormalization(
      _records[SyncEntityKind.settings]!, captureSettings(),
    );

    _lastEntityValues = current;
    _rememberRecordBaselines();
    _rebuildConflicts();
    _persistRecords();
    _lastSuccessfulSyncAt = DateTime.now();
    _lastError = null;
    if (!_disposed) notifyListeners();
  }

  /// Same rollback primitive as the native workspace restore; browser storage
  /// is the only different commit adapter.
  Future<void> restorePortableBackupForCurrentWorkspace({
    required AppBackupData backup,
    required Future<void> Function() applyWorkspace,
    required Future<void> Function() rollbackAssets,
    required Future<void> Function() commitAssets,
    required Future<void> Function() commitWorkspaceSnapshot,
  }) async {
    if (!_initialized || _disposed) {
      throw StateError('同步协调器尚未准备好，不能恢复同步历史。');
    }
    PortableSyncWorkspaceValidator.validateBackup(backup: backup, accountId: accountId);
    _changeDebounce?.cancel();
    await _enqueue(() async {
      final previous = captureWorkspaceRestoreBaseline(
        orderStore: orderStore, productStore: productStore,
        nodePresetStore: nodePresetStore, focusStore: focusStore,
        settings: captureSettings(),
      );
      final previousRecords = {
        for (final kind in SyncEntityKind.values)
          kind: Map<String, SyncRecord>.of(_records[kind]!),
      };
      final previousAwaiting = _awaitingInitialRemoteWorkspace;
      final previousLastSuccess = _lastSuccessfulSyncAt;
      _applyingRemote = true;
      try {
        await runWorkspaceRestoreTransaction(
          applyWorkspace: () async {
            await commitAssets();
            await applyWorkspace();
          },
          commitSyncHistory: () async {
            await _replaceRecordsFromWorkspace(backup.syncRecords!);
            await commitWorkspaceSnapshot();
          },
          rollbackWorkspace: () async {
            for (final kind in SyncEntityKind.values) {
              _records[kind]!..clear()..addAll(previousRecords[kind]!);
            }
            _awaitingInitialRemoteWorkspace = previousAwaiting;
            _lastSuccessfulSyncAt = previousLastSuccess;
            await applyWorkspaceRestoreSnapshot(
              snapshot: previous,
              orderStore: orderStore,
              productStore: productStore,
              nodePresetStore: nodePresetStore,
              focusStore: focusStore,
              beforeSettings: rollbackAssets,
              applySettings: applySettings,
            );
            _lastEntityValues = _workspaceEngine.captureEntities();
            _rememberRecordBaselines();
            _rebuildConflicts();
            _persistRecords();
          },
        );
      } finally {
        _applyingRemote = false;
      }
    });
  }

  Future<void> mergePeerRecords(
    List<Map<String, dynamic>> incoming,
  ) async {
    if (!_initialized || _disposed) return;
    await _enqueue(() async {
      if (!_awaitingInitialRemoteWorkspace) {
        await _flushLocalChanges();
      }
      _mergeDecodedRecords(incoming);
      _lastError = null;
      _applyingRemote = true;
      try {
        await _applyAllRecords();
      } finally {
        _applyingRemote = false;
      }
      if (_awaitingInitialRemoteWorkspace &&
          hasInitialRemoteWorkspaceBaseline(
            _records,
            settingsRecordId: settingsRecordId,
          )) {
        _awaitingInitialRemoteWorkspace = false;
      }
      _rebuildConflicts();
      _persistRecords();
      if (_lastError == null) _lastSuccessfulSyncAt = DateTime.now();
      _schedulePendingLocalChanges();
      if (!_disposed) notifyListeners();
      if (_lastError != null) throw StateError(_lastError!);
    });
  }

  Future<void> resolveConflict(SyncConflictView view, int candidateIndex) {
    return _enqueue(() async {
      await _flushLocalChanges();
      final record = _records[view.kind]![view.recordId];
      if (record == null) return;

      final resolved = _mergeEngine.resolveConflict(
        record: record,
        conflictId: view.conflict.id,
        candidateIndex: candidateIndex,
        deviceId: deviceId,
      );
      _records[view.kind]![view.recordId] = resolved;
      _lastError = null;
      _applyingRemote = true;
      try {
        await _applyAllRecords();
      } finally {
        _applyingRemote = false;
      }
      _rebuildConflicts();
      _persistRecords();
      if (_lastError == null) _lastSuccessfulSyncAt = DateTime.now();
      _schedulePendingLocalChanges();
      if (!_disposed) notifyListeners();
    });
  }

  Future<void> _flushLocalChanges() async {
    if (_disposed || _applyingRemote || _awaitingInitialRemoteWorkspace) {
      return;
    }
    final current = _workspaceEngine.captureEntities();
    var changed = false;

    for (final kind in SyncEntityKind.values) {
      changed |= await flushLocalSyncKind(
        accountId: accountId,
        deviceId: deviceId,
        kind: kind,
        previous: _lastEntityValues[kind]!,
        current: current[kind]!,
        mergeEngine: _mergeEngine,
        readCurrent: (id) => _records[kind]![id],
        readBaseline: (id, _) => _lastFlushedRecords[kind]![id],
        writeRecord: (record) {
          _records[kind]![record.id] = record;
          _lastFlushedRecords[kind]![record.id] = record;
        },
      );
      _lastEntityValues[kind] = current[kind]!;
    }
    if (changed) {
      _rebuildConflicts();
      _persistRecords();
      _lastSuccessfulSyncAt = DateTime.now();
      _lastError = null;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _applyAllRecords({bool preserveLocal = true}) async {
    final maintenance = _recordMaintenance;
    await maintenance.prepareForApply(
      records: _records,
      captureLocal: _workspaceEngine.captureEntities,
      awaitingInitialRemoteWorkspace: _awaitingInitialRemoteWorkspace,
    );
    for (final kind in SyncEntityKind.values) {
      final error = await _workspaceEngine.reconcileEntityRecords(
        accountId: accountId,
        deviceId: deviceId,
        kind: kind,
        records: _records[kind]!,
        localBaseline: _lastEntityValues,
        recordBaseline: _lastFlushedRecords[kind]!,
        preserveLocal: preserveLocal && !_awaitingInitialRemoteWorkspace,
        readCurrent: (id) => _records[kind]![id],
        writeRecord: (record) {
          _records[kind]![record.id] = record;
        },
      );
      if (error != null) _lastError = error;
    }
    if (_lastError == null) {
      await maintenance.persistReceiptNormalization(
        _records[SyncEntityKind.settings]!,
        _lastEntityValues[SyncEntityKind.settings]![settingsRecordId]!,
      );
    }
    await maintenance.persistFocusNormalization(
      _records[SyncEntityKind.focusSession]!,
      _lastEntityValues[SyncEntityKind.focusSession]!.values.map(
        SyncEntityCodec.focusSessionFromFields,
      ),
    );
    _rememberRecordBaselines();
  }

  void _rebuildConflicts() {
    _conflicts = _workspaceEngine.collectConflicts(_records);
  }

  Future<T> _enqueue<T>(Future<T> Function() action) =>
      _operationQueue.enqueue(
        action,
        isDisposed: () => _disposed,
        onBusy: (busy) {
          _syncBusy = busy;
          if (!_disposed) notifyListeners();
        },
        onError: (error) {
          _lastError = '网页同步失败：$error';
        },
      );

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _changeDebounce?.cancel();
    orderStore.removeListener(_onLocalChanged);
    productStore.removeListener(_onLocalChanged);
    nodePresetStore.removeListener(_onLocalChanged);
    focusStore.removeListener(_onLocalChanged);
    super.dispose();
  }
}
