import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

import '../account/account_models.dart';
import '../portability/backup_asset_rules.dart';
import '../portability/full_backup_logic.dart';
import 'public_relay_client.dart';

typedef PeerAccountStateReader = AccountSyncState Function();
typedef PeerAccountStateMerger = Future<void> Function(AccountSyncState state);
typedef PeerRecordExporter = Future<List<Map<String, dynamic>>> Function();
typedef PeerRecordMerger =
    Future<void> Function(List<Map<String, dynamic>> records);
typedef PeerAssetPathReader = FutureOr<Iterable<String>> Function();
typedef PeerAssetExists = Future<bool> Function(String relativePath);
typedef PeerAssetReader = Future<Uint8List?> Function(String relativePath);
typedef PeerAssetWriter =
    Future<void> Function(String relativePath, Uint8List bytes);
typedef PeerTargetFilter = bool Function(AccountDevice device);
typedef PeerImportHistoryReader = Future<Set<String>> Function();
typedef PeerImportHistoryMerger =
    Future<void> Function(Iterable<String> fingerprints);
typedef PeerRelayFactory = PublicRelayClient Function(String clientId);

/// Browser-compatible online sync that keeps the native Syncthing path intact.
///
/// Cloudflare only transports the app's existing SyncRecord graph. Normal edits
/// are sent as record-level deltas; startup/reconnect exchanges compact record
/// fingerprints and requests only mismatches. Every application payload is
/// AES-GCM encrypted before it leaves the device and the relay stores no
/// workspace messages, so both devices still need to be online at the same time.
class PublicPeerSyncService extends ChangeNotifier {
  PublicPeerSyncService({
    required this.accountId,
    required this.deviceId,
    required this.captureAccountState,
    required this.mergeAccountState,
    required this.exportRecords,
    required this.mergeRecords,
    this.exportAuxiliaryRecords,
    this.mergeAuxiliaryRecords,
    this.captureAssetPaths,
    this.assetExists,
    this.readAsset,
    this.writeAsset,
    this.captureImportHistory,
    this.mergeImportHistory,
    this.shouldTargetDevice,
    PeerRelayFactory? relayFactory,
    Duration heartbeatInterval = _defaultHeartbeat,
    Duration assetRetryDelay = const Duration(seconds: 15),
  })  : _relayFactory =
            relayFactory ?? ((clientId) => PublicRelayClient(clientId: clientId)),
        _heartbeatInterval = heartbeatInterval,
        _assetRetryDelay = assetRetryDelay;

  static const String _topicRoot = 'adventurers-guild-peer/v1';
  static const String _syncChannel = String.fromEnvironment(
    'APP_CHANNEL',
    defaultValue: 'release',
  );
  static const int _chunkCharacters = 22000;
  static const Duration _defaultHeartbeat = Duration(seconds: 30);

  final String accountId;
  final String deviceId;
  final PeerAccountStateReader captureAccountState;
  final PeerAccountStateMerger mergeAccountState;
  final PeerRecordExporter exportRecords;
  final PeerRecordMerger mergeRecords;
  final PeerRecordExporter? exportAuxiliaryRecords;
  final PeerRecordMerger? mergeAuxiliaryRecords;
  final PeerAssetPathReader? captureAssetPaths;
  final PeerAssetExists? assetExists;
  final PeerAssetReader? readAsset;
  final PeerAssetWriter? writeAsset;
  final PeerImportHistoryReader? captureImportHistory;
  final PeerImportHistoryMerger? mergeImportHistory;
  final PeerTargetFilter? shouldTargetDevice;
  final PeerRelayFactory _relayFactory;
  final Duration _heartbeatInterval;
  final Duration _assetRetryDelay;

  final AesGcm _cipher = AesGcm.with256bits();
  final Random _random = Random.secure();
  final Map<String, _IncomingTransfer> _incoming =
      <String, _IncomingTransfer>{};
  final Map<String, String> _lastIncomingFingerprintByPeer =
      <String, String>{};
  final Map<String, _PendingSnapshot> _pendingSnapshotByTarget =
      <String, _PendingSnapshot>{};
  Map<String, String> _lastLocalRecordFingerprints = <String, String>{};
  // Memoize the exact wire JSON, independently of the last sent baseline.
  // Equal JSON can reuse its SHA-256 even when a record map was recreated.
  final _recordFingerprints = <String, ({String json, String fingerprint})>{};
  Set<String> _lastLocalImportHistory = <String>{};
  String? _lastLocalAccountFingerprint;

  PublicRelayClient? _relay;
  Future<void>? _connecting;
  StreamSubscription<PublicRelayMessage>? _relaySubscription;
  Timer? _heartbeatTimer;
  Timer? _syncDebounce;
  Timer? _assetAvailabilityDebounce;
  final _pendingAssetRequests = <String, Set<String>>{};
  final _assetRetryPaths = <String, Set<String>>{};
  final _assetRetryTimers = <String, Timer>{};
  bool _sendingPendingAssets = false;
  SecretKey? _secretKey;
  String? _roomHash;
  String? _roomAnchorId;
  bool _disposed = false;
  bool _starting = false;
  bool _syncing = false;
  bool _transmitting = false;
  bool _reconciliationPending = false;
  final _pendingManifestReplies = <String>{};
  Set<String> _knownTargets = <String>{};
  bool _deltaPending = false;
  bool _connected = false;
  String? _lastError;
  String? _receiveError;
  DateTime? _lastPeerResponseAt;
  DateTime? _lastSuccessfulSyncAt;

  bool get connected => _connected && _relay?.connected == true;
  // The internal send lock also covers local fingerprint comparison. Only
  // an actual transfer should change the user-visible busy status.
  bool get syncing => _transmitting;
  String? get lastError => _receiveError ?? _lastError;
  DateTime? get lastPeerResponseAt => _lastPeerResponseAt;
  DateTime? get lastSuccessfulSyncAt => _lastSuccessfulSyncAt;

  Future<void> start() async {
    if (_disposed || _starting || _relay != null) return;
    _starting = true;
    try {
      await _prepareRoom();
      if (_disposed) return;
      _knownTargets = _targetIds().toSet();
      final relay = _relayFactory(_relayClientId());
      _relay = relay;
      _relaySubscription = relay.messages.listen(
        (message) => unawaited(_handleRelayMessage(message)),
      );
      await _connectRelay();
      if (_disposed) return;
      _heartbeatTimer = Timer.periodic(_heartbeatInterval, (_) {
        unawaited(_heartbeatTick());
      });
      await _publishManifest();
    } catch (error) {
      _lastError = '在线同步启动失败：$error';
      _connected = false;
      if (!_disposed) notifyListeners();
    } finally {
      _starting = false;
    }
  }

  String _currentRoomAnchor() {
    final state = captureAccountState();
    if (state.accountId != accountId || state.devices.isEmpty) {
      throw StateError('账号设备身份尚未准备好');
    }

    final devices = state.devices.values.toList(growable: false)
      ..sort((left, right) {
        final time = left.firstSeenAt.compareTo(right.firstSeenAt);
        return time == 0 ? left.id.compareTo(right.id) : time;
      });
    return devices.first.id;
  }

  Future<void> _prepareRoom() async {
    final anchor = _currentRoomAnchor();
    final seed =
        'guild-peer-sync-v2\u0000$_syncChannel\u0000$accountId\u0000$anchor';
    final roomDigest = await Sha256().hash(utf8.encode(seed));
    final keyDigest = await Sha256().hash(
      utf8.encode('guild-peer-key-v1\u0000$seed'),
    );
    _roomHash = _hex(roomDigest.bytes).substring(0, 32);
    _secretKey = SecretKey(keyDigest.bytes);
    _roomAnchorId = anchor;
  }

  String _relayClientId() {
    final compact = base64Url
        .encode(utf8.encode(deviceId))
        .replaceAll('=', '');
    final tail = compact.length <= 12
        ? compact
        : compact.substring(compact.length - 12);
    final nonce = _random.nextInt(0x7fffffff).toRadixString(36);
    return 'ag-$tail-$nonce';
  }

  String get _inboxTopic =>
      '$_topicRoot/${_roomHash!}/inbox/${_topicDevice(deviceId)}';

  String _topicFor(String targetDeviceId) =>
      '$_topicRoot/${_roomHash!}/inbox/${_topicDevice(targetDeviceId)}';

  String _topicDevice(String value) =>
      base64Url.encode(utf8.encode(value)).replaceAll('=', '');

  Future<void> _connectRelay() {
    final pending = _connecting;
    if (pending != null) return pending;
    final next = _openRelay();
    _connecting = next;
    return next.whenComplete(() => _connecting = null);
  }

  Future<void> _openRelay() async {
    final relay = _relay;
    if (relay == null || _disposed) return;
    _lastPeerResponseAt = null;
    try {
      await relay.connect(<String>[_inboxTopic]);
      _connected = relay.connected;
      if (_connected) _lastError = null;
    } catch (error) {
      _connected = false;
      _lastError = '在线同步连接失败：$error';
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> _heartbeatTick() async {
    if (_disposed || _starting || _syncing || _connecting != null) return;
    _dropExpiredTransfers();

    // An open relay socket is already a live listener. Do not resend workspace
    // snapshots just because a peer has not acknowledged an earlier attempt:
    // the peer may simply be offline, and repeating the full snapshot forever
    // wastes relay traffic. When that peer later comes online it sends its own
    // startup snapshot with requestReply=true, which makes this device answer
    // once with its latest state.
    if (_relay?.connected == true) return;

    _connected = false;
    await _connectRelay();
    if (_relay?.connected == true) {
      await _publishManifest();
      notifyAssetAvailabilityChanged();
    }
  }

  /// Explicit sync and foreground resume must reconcile record fingerprints
  /// even when this device has no local edits. A relay socket being open does
  /// not imply that the peer received our previous manifest.
  void requestReconciliation() {
    if (_disposed || _starting) return;
    if (_relay == null) {
      unawaited(start());
      return;
    }
    if (_syncing) {
      _reconciliationPending = true;
      return;
    }
    unawaited(_publishManifest());
  }

  void _beginTransmission() {
    if (_disposed || _transmitting) return;
    _transmitting = true;
    notifyListeners();
  }

  void _finishSending() {
    _syncing = false;
    _transmitting = false;
    if (_disposed) return;
    notifyListeners();
    if (_pendingManifestReplies.isNotEmpty) {
      final target = _pendingManifestReplies.first;
      _pendingManifestReplies.remove(target);
      unawaited(_publishManifest(onlyTarget: target, requestReply: false));
    } else if (_reconciliationPending) {
      _reconciliationPending = false;
      _deltaPending = false;
      unawaited(_publishManifest());
    } else if (_deltaPending) {
      _deltaPending = false;
      requestSync();
    }
  }

  /// The direct transport or account membership changed. Only a newly
  /// eligible peer needs a manifest; stable status polls send nothing.
  void notifyTargetsChanged() {
    if (_disposed || _starting || _relay == null) return;
    final targets = _targetIds().toSet();
    final added = targets.difference(_knownTargets).isNotEmpty;
    _knownTargets = targets;
    if (added) requestReconciliation();
  }

  void requestSync({bool immediate = false}) {
    if (_disposed) return;
    _syncDebounce?.cancel();
    if (immediate) {
      unawaited(_publishDelta());
      return;
    }
    _syncDebounce = Timer(
      const Duration(milliseconds: 700),
      () => unawaited(_publishDelta()),
    );
  }

  List<String> _targetIds({
    String? onlyTarget,
  }) {
    final state = captureAccountState();
    if (state.accountId != accountId || state.isRevoked(deviceId)) {
      return const <String>[];
    }
    return <String>[
      for (final device in state.activeDevices)
        if (device.id != deviceId &&
            (onlyTarget == null
                ? (shouldTargetDevice?.call(device) ?? true)
                : device.id == onlyTarget))
          device.id,
    ];
  }

  Future<_RecordIndex> _recordIndex({Set<String>? keys}) async {
    final records = await _exportAllRecords();
    final byKey = <String, Map<String, dynamic>>{};
    final fingerprints = <String, String>{};
    for (final raw in records) {
      final key = _recordKey(raw);
      if (key == null || (keys != null && !keys.contains(key))) continue;
      final normalized = Map<String, dynamic>.from(raw);
      final json = jsonEncode(normalized);
      final previous = _recordFingerprints[key];
      final fingerprint = previous != null && previous.json == json
          ? previous.fingerprint
          : _hex((await Sha256().hash(utf8.encode(json))).bytes);
      _recordFingerprints[key] = (json: json, fingerprint: fingerprint);
      byKey[key] = normalized;
      fingerprints[key] = fingerprint;
    }
    if (keys == null) {
      _recordFingerprints.removeWhere((key, _) => !byKey.containsKey(key));
    }
    return _RecordIndex(records: byKey, fingerprints: fingerprints);
  }

  // Auxiliary records use the existing manifest/delta machinery, but never
  // enter the workspace CRDT decoder (including on older peers).
  bool _isAuxiliaryKey(String key) => key.startsWith('aux.');

  Future<List<Map<String, dynamic>>> _exportAllRecords() async => [
    ...await exportRecords(),
    ...?await exportAuxiliaryRecords?.call(),
  ];

  Map<String, dynamic> _recordPayload(Iterable<Map<String, dynamic>> records) => {
    'records': [
      for (final record in records)
        if (!_isAuxiliaryKey(_recordKey(record)!)) record,
    ],
    if (exportAuxiliaryRecords != null)
      'auxiliaryRecords': [
        for (final record in records)
          if (_isAuxiliaryKey(_recordKey(record)!)) record,
      ],
  };

  Future<List<Map<String, dynamic>>> _mergeAuxiliaryPayload(
    Map<String, dynamic> payload,
  ) async {
    final raw = payload['auxiliaryRecords'];
    final merger = mergeAuxiliaryRecords;
    if (raw is! List || merger == null) return [];
    final records = [
      for (final item in raw)
        if (item is Map && _isAuxiliaryKey(item['kind']?.toString() ?? ''))
          item.map((key, value) => MapEntry(key.toString(), value)),
    ];
    if (records.isNotEmpty) await merger(records);
    return records;
  }

  String? _recordKey(Map<String, dynamic> raw) {
    final kind = raw['kind'];
    final id = raw['id'];
    if (kind is! String || kind.isEmpty || id is! String || id.isEmpty) {
      return null;
    }
    return '$kind\u0000$id';
  }

  Future<String> _fingerprint(Object? value) async {
    return _hex((await Sha256().hash(utf8.encode(jsonEncode(value)))).bytes);
  }

  Future<Set<String>> _importHistory() async {
    final reader = captureImportHistory;
    if (reader == null) return const <String>{};
    final values = await reader();
    return values.where((item) => item.isNotEmpty).toSet();
  }

  Future<String> _importHistoryFingerprint(Set<String> values) async {
    final sorted = values.toList()..sort();
    return _fingerprint(sorted);
  }

  Future<void> _publishManifest({
    String? onlyTarget,
    bool requestReply = true,
  }) async {
    if (_disposed) return;
    if (_syncing) {
      if (onlyTarget != null && !requestReply) {
        _pendingManifestReplies.add(onlyTarget);
      } else {
        _reconciliationPending = true;
      }
      return;
    }
    await _sendChanges(onlyTarget: onlyTarget, send: (targets) async {
      final state = captureAccountState();
      final index = await _recordIndex();
      final importHistory = await _importHistory();
      final accountFingerprint = await _fingerprint(state.toJson());
      final payload = <String, dynamic>{
        'type': 'manifest',
        'accountId': accountId,
        'sender': deviceId,
        'requestReply': requestReply,
        'account': state.toJson(),
        'records': {
          for (final entry in index.fingerprints.entries)
            if (!_isAuxiliaryKey(entry.key)) entry.key: entry.value,
        },
        if (exportAuxiliaryRecords != null)
          'auxiliaryManifest': {
            for (final entry in index.fingerprints.entries)
              if (_isAuxiliaryKey(entry.key)) entry.key: entry.value,
          },
        if (captureImportHistory != null)
          'importHistoryFingerprint':
              await _importHistoryFingerprint(importHistory),
      };
      _beginTransmission();
      for (final target in targets) {
        await _sendEncrypted(target, payload);
      }
      // A reply to one peer must not consume unsent edits for other peers.
      if (onlyTarget == null) {
        _rememberSentState(index.fingerprints, importHistory, accountFingerprint);
      }
    }, errorLabel: '发送同步摘要失败');
  }

  Future<void> _publishDelta({
    String? onlyTarget,
  }) async {
    if (_syncing) {
      _deltaPending = true;
      return;
    }
    await _sendChanges(onlyTarget: onlyTarget, send: (targets) async {
      final state = captureAccountState();
      final index = await _recordIndex();
      final importHistory = await _importHistory();
      final accountFingerprint = await _fingerprint(state.toJson());

      final changedKeys = <String>{
        for (final entry in index.fingerprints.entries)
          if (_lastLocalRecordFingerprints[entry.key] != entry.value)
            entry.key,
      };
      final addedImportHistory =
          importHistory.difference(_lastLocalImportHistory);
      final accountChanged =
          _lastLocalAccountFingerprint != accountFingerprint;
      if (changedKeys.isEmpty &&
          addedImportHistory.isEmpty &&
          !accountChanged) {
        _lastError = null;
        return;
      }

      final changeId =
          '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-'
          '${_random.nextInt(0x7fffffff).toRadixString(36)}';
      final payload = <String, dynamic>{
        'type': 'delta',
        'changeId': changeId,
        'accountId': accountId,
        'sender': deviceId,
        if (accountChanged) 'account': state.toJson(),
        ..._recordPayload([
          for (final key in changedKeys) index.records[key]!,
        ]),
        if (addedImportHistory.isNotEmpty)
          'importHistoryAdded': addedImportHistory.toList(growable: false),
      };
      _beginTransmission();
      for (final target in targets) {
        await _sendEncrypted(target, payload);
      }

      _rememberSentState(index.fingerprints, importHistory, accountFingerprint);
    }, errorLabel: '发送同步增量失败');
  }

  Future<void> _sendChanges({
    required String? onlyTarget,
    required Future<void> Function(List<String>) send,
    required String errorLabel,
  }) async {
    if (_disposed || _syncing) return;
    _syncing = true;
    try {
      if (_roomAnchorId != _currentRoomAnchor()) {
        // Imported device history can reveal the original account anchor.
        // Rejoin once using that identity instead of staying in a stale room.
        await _prepareRoom();
        _lastPeerResponseAt = null;
        _incoming.clear();
        await _connectRelay();
      } else if (_relay?.connected != true) {
        await _connectRelay();
      }
      if (_relay?.connected != true) return;
      final targets = _targetIds(onlyTarget: onlyTarget);
      if (targets.isEmpty) return;
      await send(targets);
    } catch (error) {
      _lastError = '$errorLabel：$error';
    } finally {
      _finishSending();
    }
  }

  void _rememberSentState(
    Map<String, String> fingerprints,
    Set<String> importHistory,
    String accountFingerprint,
  ) {
    _lastLocalRecordFingerprints = Map<String, String>.from(fingerprints);
    _lastLocalImportHistory = Set<String>.from(importHistory);
    _lastLocalAccountFingerprint = accountFingerprint;
    _lastError = null;
  }

  Future<void> _publishSnapshot({
    String? onlyTarget,
    bool requestReply = true,
  }) async {
    if (_disposed || _syncing) return;
    if (_relay?.connected != true) {
      await _connectRelay();
      if (_relay?.connected != true) return;
    }

    final state = captureAccountState();
    if (state.accountId != accountId || state.isRevoked(deviceId)) return;

    final targets = <String>[
      for (final device in state.activeDevices)
        if (device.id != deviceId &&
            (onlyTarget == null || device.id == onlyTarget) &&
            (shouldTargetDevice?.call(device) ?? true))
          device.id,
    ];
    if (targets.isEmpty) {
      if (onlyTarget != null) {
        _pendingSnapshotByTarget.remove(onlyTarget);
      }
      return;
    }

    _syncing = true;
    _beginTransmission();
    try {
      final records = await _exportAllRecords();
      final assets = <String>{
        ...?await captureAssetPaths?.call(),
      }.toList(growable: false)
        ..sort();

      final snapshotId =
          '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-'
          '${_random.nextInt(0x7fffffff).toRadixString(36)}';
      final payload = <String, dynamic>{
        'type': 'snapshot',
        'snapshotId': snapshotId,
        'requestReply': requestReply,
        'accountId': accountId,
        'sender': deviceId,
        'account': state.toJson(),
        ..._recordPayload(records),
        'assets': assets,
      };
      for (final target in targets) {
        _pendingSnapshotByTarget[target] = _PendingSnapshot(
          snapshotId: snapshotId,
          requestReply: requestReply,
        );
        await _sendEncrypted(target, payload);
      }
      _lastError = null;
    } catch (error) {
      _lastError = '发送同步数据失败：$error';
    } finally {
      _finishSending();
    }
  }

  Future<void> _sendEncrypted(
    String targetDeviceId,
    Map<String, dynamic> payload,
  ) async {
    final relay = _relay;
    final secretKey = _secretKey;
    if (secretKey == null) return;

    final clear = utf8.encode(jsonEncode(payload));
    final box = await _cipher.encrypt(clear, secretKey: secretKey);
    final protected = jsonEncode(<String, dynamic>{
      'nonce': base64UrlEncode(box.nonce),
      'mac': base64UrlEncode(box.mac.bytes),
      'cipher': base64UrlEncode(box.cipherText),
    });

    final transferId =
        '${deviceId.substring(0, min(8, deviceId.length))}-'
        '${DateTime.now().microsecondsSinceEpoch}-'
        '${_random.nextInt(0x7fffffff).toRadixString(36)}';
    final total = (protected.length / _chunkCharacters).ceil().clamp(1, 100000);

    for (var index = 0; index < total; index++) {
      final start = index * _chunkCharacters;
      final end = min(protected.length, start + _chunkCharacters);
      final frame = jsonEncode(<String, dynamic>{
        'v': 1,
        'id': transferId,
        'from': deviceId,
        'to': targetDeviceId,
        'index': index,
        'total': total,
        'data': protected.substring(start, end),
      });
      if (_disposed) return;
      if (relay == null || !relay.connected) {
        throw StateError('在线同步尚未连接');
      }
      relay.publish(_topicFor(targetDeviceId), frame);
      if (index % 8 == 7) {
        await Future<void>.delayed(const Duration(milliseconds: 8));
      }
    }
  }

  Future<void> _handleRelayMessage(PublicRelayMessage message) async {
    if (_disposed || message.topic != _inboxTopic) return;

    Map<String, dynamic> frame;
    try {
      final raw = jsonDecode(message.payload);
      if (raw is! Map) return;
      frame = raw.map((key, value) => MapEntry(key.toString(), value));
    } catch (_) {
      return;
    }

    if (frame['v'] != 1 ||
        frame['to'] != deviceId ||
        frame['from'] is! String ||
        frame['id'] is! String ||
        frame['index'] is! int ||
        frame['total'] is! int ||
        frame['data'] is! String) {
      return;
    }

    final sender = frame['from'] as String;
    if (sender == deviceId) return;
    final localState = captureAccountState();
    if (localState.isRevoked(sender)) return;

    final total = frame['total'] as int;
    final index = frame['index'] as int;
    if (total <= 0 || total > 100000 || index < 0 || index >= total) return;

    final id = frame['id'] as String;
    final transfer = _incoming.putIfAbsent(
      id,
      () => _IncomingTransfer(sender: sender, total: total),
    );
    if (transfer.sender != sender || transfer.total != total) {
      _incoming.remove(id);
      return;
    }
    transfer.chunks[index] = frame['data'] as String;
    transfer.lastUpdatedAt = DateTime.now();
    if (transfer.chunks.length != total) return;

    _incoming.remove(id);
    final protected = StringBuffer();
    for (var i = 0; i < total; i++) {
      final chunk = transfer.chunks[i];
      if (chunk == null) return;
      protected.write(chunk);
    }
    await _handleEncrypted(sender, protected.toString());
  }

  Future<void> _handleEncrypted(String sender, String source) async {
    final secretKey = _secretKey;
    if (secretKey == null) return;

    Map<String, dynamic> payload;
    try {
      final raw = jsonDecode(source);
      if (raw is! Map ||
          raw['nonce'] is! String ||
          raw['mac'] is! String ||
          raw['cipher'] is! String) {
        return;
      }
      final box = SecretBox(
        base64Url.decode(raw['cipher'] as String),
        nonce: base64Url.decode(raw['nonce'] as String),
        mac: Mac(base64Url.decode(raw['mac'] as String)),
      );
      final clear = await _cipher.decrypt(box, secretKey: secretKey);
      if (_disposed) return;
      final clearText = utf8.decode(clear);
      final decoded = jsonDecode(clearText);
      if (decoded is! Map) return;
      payload = decoded.map((key, value) => MapEntry(key.toString(), value));
      if (payload['accountId'] != accountId ||
          payload['sender'] != sender ||
          payload['type'] is! String) {
        return;
      }

    } catch (_) {
      // Unauthenticated or malformed relay frames are not workspace errors.
      return;
    }

    _lastPeerResponseAt = DateTime.now();
    try {
      switch (payload['type'] as String) {
        case 'manifest':
          await _receiveManifest(sender, payload);
          break;
        case 'record-request':
          final rawKeys = payload['keys'];
          if (rawKeys is! List) return;
          await _sendRequestedRecords(
            sender,
            rawKeys.whereType<String>(),
          );
          break;
        case 'import-history-request':
          await _sendImportHistory(sender);
          break;
        case 'import-history':
          await _receiveImportHistory(payload);
          break;
        case 'delta':
          await _receiveDelta(sender, payload);
          break;
        case 'delta-ack':
          final changeId = payload['changeId'];
          if (changeId is! String || changeId.isEmpty) return;
          _lastSuccessfulSyncAt = DateTime.now();
          _lastError = null;
          if (!_disposed) notifyListeners();
          break;
        case 'snapshot':
          final snapshotId = payload['snapshotId'];
          if (snapshotId is! String || snapshotId.isEmpty) return;
          final contentPayload = Map<String, dynamic>.from(payload)
            ..remove('snapshotId');
          final contentBytes = utf8.encode(jsonEncode(contentPayload));
          final fingerprint =
              _hex((await Sha256().hash(contentBytes)).bytes);
          final requestReply = payload['requestReply'] != false;
          if (_lastIncomingFingerprintByPeer[sender] == fingerprint) {
            await _ackSnapshot(sender, snapshotId);
            if (requestReply) {
              unawaited(
                _publishSnapshot(
                  onlyTarget: sender,
                  requestReply: false,
                ),
              );
            }
            return;
          }
          await _receiveSnapshot(sender, payload);
          _lastIncomingFingerprintByPeer[sender] = fingerprint;
          await _ackSnapshot(sender, snapshotId);
          if (requestReply) {
            unawaited(
              _publishSnapshot(
                onlyTarget: sender,
                requestReply: false,
              ),
            );
          }
          break;
        case 'snapshot-ack':
          final snapshotId = payload['snapshotId'];
          if (snapshotId is! String || snapshotId.isEmpty) return;
          final pending = _pendingSnapshotByTarget[sender];
          if (pending?.snapshotId == snapshotId) {
            _pendingSnapshotByTarget.remove(sender);
            _lastSuccessfulSyncAt = DateTime.now();
            _lastError = null;
            if (!_disposed) notifyListeners();
          }
          break;
        case 'asset-request':
          await _receiveAssetRequest(sender, payload);
          break;
        case 'asset':
          await _receiveAsset(sender, payload);
          break;
      }
      if (payload['type'] == 'delta' || payload['type'] == 'snapshot' ||
          payload['type'] == 'asset') {
        _receiveError = null;
      }
    } catch (error) {
      _receiveError = '处理在线同步数据失败：$error';
      debugPrint(_receiveError);
    }
    if (!_disposed) notifyListeners();
  }

  Future<bool> _mergeIncomingAccount(Map<dynamic, dynamic> raw) async {
    final incoming = AccountSyncState.fromCompatibleJson(
      raw.map((key, value) => MapEntry(key.toString(), value)),
    );
    if (incoming.accountId != accountId) return false;
    await mergeAccountState(incoming);
    return true;
  }

  Future<void> _receiveManifest(
    String sender,
    Map<String, dynamic> payload,
  ) async {
    final accountRaw = payload['account'];
    final manifestRaw = payload['records'];
    if (accountRaw is! Map || manifestRaw is! Map) return;

    if (!await _mergeIncomingAccount(accountRaw) ||
        captureAccountState().isRevoked(deviceId)) {
      return;
    }

    final remoteManifest = <String, String>{
      for (final entry in manifestRaw.entries)
        if (entry.key is String && entry.value is String)
          entry.key as String: entry.value as String,
    };
    final auxiliaryManifest = payload['auxiliaryManifest'];
    if (mergeAuxiliaryRecords != null && auxiliaryManifest is Map) {
      for (final entry in auxiliaryManifest.entries) {
        if (entry.key is String && entry.value is String &&
            _isAuxiliaryKey(entry.key as String)) {
          remoteManifest[entry.key as String] = entry.value as String;
        }
      }
    }
    final localIndex = await _recordIndex();
    final needed = <String>[
      for (final entry in remoteManifest.entries)
        if (localIndex.fingerprints[entry.key] != entry.value) entry.key,
    ];

    if (needed.isNotEmpty) {
      await _sendEncrypted(sender, <String, dynamic>{
        'type': 'record-request',
        'accountId': accountId,
        'sender': deviceId,
        'keys': needed,
      });
    }

    var historyMatches = true;
    final remoteHistoryFingerprint = payload['importHistoryFingerprint'];
    if (remoteHistoryFingerprint is String &&
        captureImportHistory != null &&
        mergeImportHistory != null) {
      final localHistory = await _importHistory();
      if (await _importHistoryFingerprint(localHistory) !=
          remoteHistoryFingerprint) {
        historyMatches = false;
        await _sendEncrypted(sender, <String, dynamic>{
          'type': 'import-history-request',
          'accountId': accountId,
          'sender': deviceId,
        });
      }
      _lastLocalImportHistory = Set<String>.from(localHistory);
    }

    final assetsComplete = await _requestMissingAssets(sender, records: localIndex.records.values);

    if (payload['requestReply'] != false) {
      unawaited(
        _publishManifest(
          onlyTarget: sender,
          requestReply: false,
        ),
      );
    }

    if (needed.isEmpty && historyMatches && assetsComplete) {
      _lastSuccessfulSyncAt = DateTime.now();
      _receiveError = null;
    }
    _lastError = null;
    if (!_disposed) notifyListeners();
  }

  Future<void> _sendImportHistory(String sender) async {
    if (captureImportHistory == null) return;
    final values = await _importHistory();
    await _sendEncrypted(sender, <String, dynamic>{
      'type': 'import-history',
      'accountId': accountId,
      'sender': deviceId,
      'fingerprints': values.toList(growable: false)..sort(),
    });
    _lastLocalImportHistory = Set<String>.from(values);
  }

  Future<void> _receiveImportHistory(Map<String, dynamic> payload) async {
    final merger = mergeImportHistory;
    final raw = payload['fingerprints'];
    if (merger == null || raw is! List) return;
    final values =
        raw.whereType<String>().where((item) => item.isNotEmpty).toSet();
    if (values.isEmpty) return;
    await merger(values);
    _lastLocalImportHistory = await _importHistory();
  }

  Future<void> _sendRequestedRecords(
    String sender,
    Iterable<String> keys,
  ) async {
    final requested = keys.toSet();
    if (requested.isEmpty) return;

    final byKey = <String, Map<String, dynamic>>{};
    for (final raw in await _exportAllRecords()) {
      final key = _recordKey(raw);
      if (key != null && requested.contains(key)) {
        byKey[key] = Map<String, dynamic>.from(raw);
      }
    }
    final records = <Map<String, dynamic>>[
      for (final key in requested)
        if (byKey[key] != null) byKey[key]!,
    ];
    if (records.isEmpty) return;

    final changeId =
        '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-'
        '${_random.nextInt(0x7fffffff).toRadixString(36)}';
    await _sendEncrypted(sender, <String, dynamic>{
      'type': 'delta',
      'changeId': changeId,
      'accountId': accountId,
      'sender': deviceId,
      'account': captureAccountState().toJson(),
      ..._recordPayload(records),
    });
  }

  Future<void> _receiveDelta(
    String sender,
    Map<String, dynamic> payload,
  ) async {
    final changeId = payload['changeId'];
    final rawRecords = payload['records'];
    if (changeId is! String || changeId.isEmpty || rawRecords is! List) {
      return;
    }

    final accountRaw = payload['account'];
    if (accountRaw is Map) {
      if (!await _mergeIncomingAccount(accountRaw) ||
          captureAccountState().isRevoked(deviceId)) {
        return;
      }
    }

    final records = <Map<String, dynamic>>[
      for (final item in rawRecords)
        if (item is Map)
          item.map((key, value) => MapEntry(key.toString(), value)),
    ];
    if (records.isNotEmpty) {
      await mergeRecords(records);
    }
    records.addAll(await _mergeAuxiliaryPayload(payload));

    final historyAdded = payload['importHistoryAdded'];
    if (historyAdded is List && mergeImportHistory != null) {
      final values = historyAdded
          .whereType<String>()
          .where((item) => item.isNotEmpty)
          .toSet();
      if (values.isNotEmpty) await mergeImportHistory!(values);
    }

    // A received delta only establishes a baseline for the records it
    // actually delivered. Never mark unrelated local edits as already sent.
    // If a local merge produced different content, leave it pending.
    final incomingByKey = <String, Map<String, dynamic>>{};
    for (final record in records) {
      final key = _recordKey(record);
      if (key != null) incomingByKey[key] = record;
    }
    Iterable<Map<String, dynamic>> changedRecords = const [];
    if (incomingByKey.isNotEmpty) {
      final localIndex = await _recordIndex(keys: incomingByKey.keys.toSet());
      changedRecords = localIndex.records.values;
      for (final entry in localIndex.records.entries) {
        if (jsonEncode(entry.value) == jsonEncode(incomingByKey[entry.key])) {
          _lastLocalRecordFingerprints[entry.key] =
              localIndex.fingerprints[entry.key]!;
        }
      }
    }
    if (historyAdded is List && mergeImportHistory != null) {
      final currentHistory = await _importHistory();
      _lastLocalImportHistory.addAll(
        historyAdded.whereType<String>().where(currentHistory.contains),
      );
    }
    if (accountRaw is Map) {
      final currentAccount = captureAccountState().toJson();
      if (jsonEncode(currentAccount) == jsonEncode(accountRaw)) {
        _lastLocalAccountFingerprint = await _fingerprint(currentAccount);
      }
    }

    await _requestMissingAssets(sender, records: changedRecords);

    await _sendEncrypted(sender, <String, dynamic>{
      'type': 'delta-ack',
      'changeId': changeId,
      'accountId': accountId,
      'sender': deviceId,
    });

    _lastSuccessfulSyncAt = DateTime.now();
    _lastError = null;
    if (!_disposed) notifyListeners();
  }

  Future<bool> _requestMissingAssets(String sender, {
    Iterable<Map<String, dynamic>> records = const [],
  }) async {
    final exists = assetExists;
    final paths = captureAssetPaths;
    if (exists == null || paths == null) return true;

    final missing = <String>[];
    for (final path in {
      ...await paths(),
      for (final image in syncCurrentWorkspaceSettingImages(records)) image.relativePath,
      for (final image in syncConflictWorkspaceImages(records)) image.relativePath,
    }) {
      if (path.isEmpty) continue;
      if (!await exists(path)) missing.add(path);
    }

    if (missing.isNotEmpty) {
      await _sendAssetRequests(sender, missing);
      _scheduleAssetRetry(sender, missing);
    }
    return missing.isEmpty;
  }

  Future<void> _sendAssetRequests(String sender, List<String> missing) async {
    for (var start = 0; start < missing.length; start += 200) {
      final end = min(missing.length, start + 200);
      await _sendEncrypted(sender, <String, dynamic>{
        'type': 'asset-request',
        'accountId': accountId,
        'sender': deviceId,
        'paths': missing.sublist(start, end),
      });
    }
  }

  // A live relay is not a delivery guarantee. Retry outstanding assets once
  // per reconciliation batch, without a periodic network polling loop.
  void _scheduleAssetRetry(String sender, Iterable<String> paths) {
    if (_disposed) return;
    _assetRetryPaths.putIfAbsent(sender, () => <String>{}).addAll(paths);
    _assetRetryTimers.putIfAbsent(sender, () => Timer(_assetRetryDelay, () {
      _assetRetryTimers.remove(sender);
      final pending = _assetRetryPaths.remove(sender);
      if (pending != null) unawaited(_retryMissingAssets(sender, pending));
    }));
  }

  Future<void> _retryMissingAssets(String sender, Set<String> pending) async {
    final exists = assetExists;
    if (_disposed || exists == null || _relay?.connected != true ||
        captureAccountState().isRevoked(sender)) {
      return;
    }
    try {
      final missing = <String>[];
      for (final path in pending) {
        if (_disposed) return;
        if (!await exists(path)) missing.add(path);
      }
      if (!_disposed && _relay?.connected == true && missing.isNotEmpty) {
        await _sendAssetRequests(sender, missing);
      }
    } catch (error) {
      debugPrint('背景及素材补传失败：$error');
    }
  }

  Future<void> _ackSnapshot(String sender, String snapshotId) async {
    await _sendEncrypted(sender, <String, dynamic>{
      'type': 'snapshot-ack',
      'snapshotId': snapshotId,
      'accountId': accountId,
      'sender': deviceId,
    });
  }

  Future<void> _receiveSnapshot(
    String sender,
    Map<String, dynamic> payload,
  ) async {
    final accountRaw = payload['account'];
    final recordRaw = payload['records'];
    if (accountRaw is! Map || recordRaw is! List) return;

    final incomingAccount = AccountSyncState.fromCompatibleJson(
      accountRaw.map((key, value) => MapEntry(key.toString(), value)),
    );
    if (incomingAccount.accountId != accountId) return;

    final localBefore = captureAccountState();
    if (localBefore.isRevoked(sender)) return;

    final records = <Map<String, dynamic>>[];
    for (final item in recordRaw) {
      if (item is Map) {
        records.add(
          item.map((key, value) => MapEntry(key.toString(), value)),
        );
      }
    }

    await mergeAccountState(incomingAccount);
    if (captureAccountState().isRevoked(deviceId)) return;
    await mergeRecords(records);
    await _mergeAuxiliaryPayload(payload);

    // A legacy full snapshot may still arrive from Beta 228. Treat the merged
    // records as the new relay baseline so normal store notifications do not
    // echo the same data back through the new incremental protocol.
    final localIndex = await _recordIndex();
    _lastLocalRecordFingerprints =
        Map<String, String>.from(localIndex.fingerprints);
    _lastLocalAccountFingerprint =
        await _fingerprint(captureAccountState().toJson());

    await _requestMissingAssets(sender, records: localIndex.records.values);
    final missing = <String>[];
    final exists = assetExists;
    final assetList = payload['assets'];
    if (exists != null && assetList is List) {
      for (final value in assetList.whereType<String>()) {
        if (value.isEmpty || missing.length >= 200) continue;
        try {
          if (!await exists(value)) missing.add(value);
        } catch (_) {}
      }
    }
    if (missing.isNotEmpty) {
      await _sendEncrypted(sender, <String, dynamic>{
        'type': 'asset-request',
        'accountId': accountId,
        'sender': deviceId,
        'paths': missing,
      });
    }

    _lastSuccessfulSyncAt = DateTime.now();
    _lastError = null;
    if (!_disposed) notifyListeners();
  }

  Future<void> _receiveAssetRequest(
    String sender,
    Map<String, dynamic> payload,
  ) async {
    if (readAsset == null) return;
    final rawPaths = payload['paths'];
    if (rawPaths is! List) return;
    final pending = _pendingAssetRequests.putIfAbsent(sender, () => <String>{});
    pending.addAll(rawPaths.whereType<String>().where(BackupAssetRules.isAllowedAssetPath).take(200));
    await _sendAvailableAssets();
  }

  /// Called by actual storage/transport changes, not by a network polling
  /// timer. An unanswered request stays local until its original arrives.
  void notifyAssetAvailabilityChanged() {
    if (_disposed || _pendingAssetRequests.isEmpty ||
        _assetAvailabilityDebounce?.isActive == true) {
      return;
    }
    _assetAvailabilityDebounce = Timer(const Duration(milliseconds: 200), () {
      unawaited(_sendAvailableAssets());
    });
  }

  Future<void> _sendAvailableAssets() async {
    final reader = readAsset;
    if (_disposed || reader == null || _relay?.connected != true) return;
    if (_sendingPendingAssets) {
      notifyAssetAvailabilityChanged();
      return;
    }
    _sendingPendingAssets = true;
    try {
      final state = captureAccountState();
      for (final sender in _pendingAssetRequests.keys.toList()) {
        if (_disposed) return;
        final pending = _pendingAssetRequests[sender]!;
        if (state.isRevoked(sender)) {
          _pendingAssetRequests.remove(sender);
          continue;
        }
        for (final path in pending.toList()) {
          if (_disposed) return;
          try {
            final bytes = await reader(path);
            if (bytes == null) continue;
            await _sendEncrypted(sender, <String, dynamic>{
              'type': 'asset', 'accountId': accountId,
              'sender': deviceId, 'path': path, 'bytes': base64Encode(bytes),
            });
            pending.remove(path);
          } catch (_) {
            // Keep the request for the next actual local asset change.
          }
        }
        if (pending.isEmpty) _pendingAssetRequests.remove(sender);
      }
    } finally {
      _sendingPendingAssets = false;
    }
  }

  Future<void> _receiveAsset(
    String sender,
    Map<String, dynamic> payload,
  ) async {
    final writer = writeAsset;
    final path = payload['path'];
    final encoded = payload['bytes'];
    if (writer == null || path is! String || encoded is! String) return;

    final state = captureAccountState();
    if (state.isRevoked(sender)) return;

    final bytes = Uint8List.fromList(base64Decode(encoded));
    await writer(path, bytes);
    notifyAssetAvailabilityChanged();
    _lastSuccessfulSyncAt = DateTime.now();
    _lastError = null;
  }

  void _dropExpiredTransfers() {
    final cutoff = DateTime.now().subtract(const Duration(minutes: 2));
    _incoming.removeWhere(
      (_, transfer) => transfer.lastUpdatedAt.isBefore(cutoff),
    );
  }

  String _hex(List<int> bytes) => bytes
      .map((value) => value.toRadixString(16).padLeft(2, '0'))
      .join();

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _syncDebounce?.cancel();
    _heartbeatTimer?.cancel();
    _assetAvailabilityDebounce?.cancel();
    for (final timer in _assetRetryTimers.values) {
      timer.cancel();
    }
    _assetRetryTimers.clear();
    _assetRetryPaths.clear();
    _pendingAssetRequests.clear();
    _pendingManifestReplies.clear();
    _pendingSnapshotByTarget.clear();
    _recordFingerprints.clear();
    unawaited(_relaySubscription?.cancel());
    _relaySubscription = null;
    final relay = _relay;
    _relay = null;
    if (relay != null) unawaited(relay.dispose());
    super.dispose();
  }
}

class _RecordIndex {
  const _RecordIndex({
    required this.records,
    required this.fingerprints,
  });

  final Map<String, Map<String, dynamic>> records;
  final Map<String, String> fingerprints;
}

class _PendingSnapshot {
  const _PendingSnapshot({
    required this.snapshotId,
    required this.requestReply,
  });

  final String snapshotId;
  final bool requestReply;
}

class _IncomingTransfer {
  _IncomingTransfer({required this.sender, required this.total})
      : lastUpdatedAt = DateTime.now();

  final String sender;
  final int total;
  final Map<int, String> chunks = <int, String>{};
  DateTime lastUpdatedAt;
}
