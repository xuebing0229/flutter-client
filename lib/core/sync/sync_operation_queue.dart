import 'dart:async';

/// The original native sync queue, used by both workspace coordinators.
/// Storage and transport remain platform-specific.
class SyncOperationQueue {
  Future<void> _tail = Future<void>.value();

  Future<T> enqueue<T>(
    Future<T> Function() action, {
    required bool Function() isDisposed,
    required void Function(bool busy) onBusy,
    required void Function(Object error) onError,
    bool showBusy = true,
  }) {
    final completer = Completer<T>();
    _tail = _tail
        .then<void>((_) async {
          if (isDisposed()) {
            completer.completeError(StateError('同步协调器已关闭。'));
            return;
          }
          try {
            if (showBusy) onBusy(true);
            final result = await action();
            completer.complete(result);
          } catch (error, stackTrace) {
            if (!completer.isCompleted) {
              completer.completeError(error, stackTrace);
            }
            onError(error);
          } finally {
            if (showBusy) onBusy(false);
          }
        })
        .catchError((Object _, StackTrace __) {
          // Keep the queue alive after one failed iteration.
        });
    return completer.future;
  }
}
