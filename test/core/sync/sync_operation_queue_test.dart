import 'dart:async';

import 'package:flutter_app/core/sync/sync_operation_queue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('shared sync queue serializes operations and recovers after failure', () async {
    final queue = SyncOperationQueue();
    final gate = Completer<void>();
    final events = <String>[];
    final errors = <Object>[];
    Future<T> submit<T>(Future<T> Function() action, {bool showBusy = true}) =>
        queue.enqueue(action, isDisposed: () => false,
            onBusy: (busy) => events.add('busy:$busy'),
            onError: errors.add, showBusy: showBusy);
    final first = submit(() async {
      events.add('first');
      await gate.future;
      throw StateError('failure');
    });
    final firstFailure = expectLater(first, throwsStateError);
    final second = submit(() async {
      events.add('second');
      return 42;
    }, showBusy: false);
    await Future<void>.delayed(Duration.zero);
    expect(events, ['busy:true', 'first']);
    gate.complete();
    await firstFailure;
    expect(await second, 42);
    expect(events, ['busy:true', 'first', 'busy:false', 'second']);
    expect(errors, hasLength(1));
  });

  test('closing the coordinator rejects queued work without running it', () async {
    final queue = SyncOperationQueue();
    final gate = Completer<void>();
    var disposed = false;
    var ran = false;
    final first = queue.enqueue(() async => gate.future,
      isDisposed: () => disposed, onBusy: (_) {}, onError: (_) {});
    final second = queue.enqueue(() async { ran = true; },
      isDisposed: () => disposed, onBusy: (_) {}, onError: (_) {});
    final rejected = expectLater(second, throwsStateError);
    await Future<void>.delayed(Duration.zero);
    disposed = true;
    gate.complete();
    await first;
    await rejected;
    expect(ran, isFalse);
  });
}
