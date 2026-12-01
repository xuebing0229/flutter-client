import 'dart:async';

import 'package:flutter/foundation.dart';

import '../sync/public_peer_sync_service.dart';

/// Owns exactly one public peer connection for a workspace. Both native and
/// web use this lifecycle so pause, resume and account exit close the same
/// timers, listener and relay client.
class WorkspacePeerSyncSession extends ChangeNotifier {
  PublicPeerSyncService? _service;
  PublicPeerSyncService? get service => _service;
  bool _disposed = false;

  void start(PublicPeerSyncService Function() create) {
    if (_disposed || _service != null) return;
    final next = create();
    _service = next;
    next.addListener(_changed);
    notifyListeners();
    unawaited(next.start());
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void stop() {
    final previous = _service;
    if (previous == null) return;
    _service = null;
    previous.removeListener(_changed);
    previous.dispose();
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}
