import 'dart:async';

/// How long to wait from [now] until the next whole second.
///
/// At an exact second this is a full second, not zero, so a tick is never
/// asked for "now again".
Duration untilNextSecond(DateTime now) {
  final intoSecond = now.millisecond * 1000 + now.microsecond;
  return Duration(microseconds: 1000000 - intoSecond);
}

/// Emits the time from [now] once immediately, then at every whole second of
/// that same clock.
///
/// A plain `Stream.periodic` ticks one second after the app started, so what
/// it shows (the clock's seconds, the analog second hand) is a random
/// fraction of a second behind the real second. Waiting for the next second
/// of the clock itself keeps every tick on the second, however late the app
/// started and whatever [now]'s offset from the device clock is.
///
/// [now] is read again at every tick, so a change of the clock (an NTP
/// correction, the user setting the device clock) is followed within a
/// second. A tick is only emitted for a second other than the last one
/// emitted: a timer that fires a hair early (the wall clock and the timer
/// clock drift apart) finds the same second and waits out the rest instead of
/// repeating it, while one that fires late (a stalled app) emits the second
/// it finds, however far along it is.
Stream<DateTime> alignedSecondTicks({required DateTime Function() now}) {
  late final StreamController<DateTime> controller;
  Timer? timer;
  var lastSecond = 0;

  int secondOf(DateTime time) => time.millisecondsSinceEpoch ~/ 1000;

  void schedule() {
    timer = Timer(untilNextSecond(now()), () {
      final time = now();
      if (secondOf(time) != lastSecond) {
        lastSecond = secondOf(time);
        controller.add(time);
      }
      schedule();
    });
  }

  controller = StreamController<DateTime>(
    onListen: () {
      final time = now();
      lastSecond = secondOf(time);
      controller.add(time);
      schedule();
    },
    onCancel: () {
      timer?.cancel();
      timer = null;
    },
  );
  return controller.stream;
}
