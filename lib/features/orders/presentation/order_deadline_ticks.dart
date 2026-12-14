import 'dart:async';

/// The dashboard and all visible countdowns share one timer. The stream
/// carries no account data and stops ticking with its last subscription.
final Stream<void> orderDeadlineTicks = _minuteTicks();

Stream<void> _minuteTicks() {
  late Timer timer;
  late final StreamController<void> ticks;
  ticks = StreamController<void>.broadcast(
    onListen: () {
      timer = Timer.periodic(
        const Duration(minutes: 1),
        (_) => ticks.add(null),
      );
    },
    onCancel: () => timer.cancel(),
  );
  return ticks.stream;
}
