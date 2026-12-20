import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/core/clock/aligned_ticks.dart';

void main() {
  group('untilNextSecond', () {
    test('waits for the rest of the current second', () {
      expect(
        untilNextSecond(DateTime(2026, 12, 20, 10, 0, 5, 250)),
        const Duration(milliseconds: 750),
      );
      expect(
        untilNextSecond(DateTime(2026, 12, 20, 10, 0, 5, 999, 500)),
        const Duration(microseconds: 500),
      );
    });

    test('at an exact second it waits a whole one, never zero', () {
      expect(
        untilNextSecond(DateTime(2026, 12, 20, 10, 0, 5)),
        const Duration(seconds: 1),
      );
    });
  });

  group('alignedSecondTicks', () {
    // The timers run on the test's fake time; the clock below follows it.
    // The test moves both in 1 ms steps so a timer sees the clock as it is
    // at that moment.
    testWidgets('emits at once, then on every second of the clock', (
      tester,
    ) async {
      final start = DateTime(2026, 12, 20, 10, 0, 5, 370);
      var elapsed = Duration.zero;
      DateTime now() => start.add(elapsed);

      final ticks = <DateTime>[];
      final sub = alignedSecondTicks(now: now).listen(ticks.add);
      addTearDown(sub.cancel);

      Future<void> run(Duration duration) async {
        for (var i = 0; i < duration.inMilliseconds; i++) {
          elapsed += const Duration(milliseconds: 1);
          await tester.pump(const Duration(milliseconds: 1));
        }
      }

      await tester.pump();
      expect(ticks.single, start);

      await run(const Duration(milliseconds: 3700));
      // Started 370 ms into a second: ticks at 6, 7, 8 and 9 s.
      expect(ticks.length, 5);
      for (final tick in ticks.skip(1)) {
        expect(tick.millisecond, 0, reason: '$tick');
      }
      expect(
        [for (final t in ticks.skip(1)) t.second],
        [6, 7, 8, 9],
      );
    });

    testWidgets(
      'a clock that starts late in a second ticks on its next second',
      (
        tester,
      ) async {
        // Starts 100 ms into a second: the first tick comes 900 ms later, on
        // the next second of this clock.
        final start = DateTime(2026, 12, 20, 10, 0, 59, 100);
        var elapsed = Duration.zero;
        DateTime now() => start.add(elapsed);

        final ticks = <DateTime>[];
        final sub = alignedSecondTicks(now: now).listen(ticks.add);
        addTearDown(sub.cancel);
        await tester.pump();
        for (var i = 0; i < 1000; i++) {
          elapsed += const Duration(milliseconds: 1);
          await tester.pump(const Duration(milliseconds: 1));
        }
        expect(ticks.last, DateTime(2026, 12, 20, 10, 1));
      },
    );

    testWidgets('stops when cancelled', (tester) async {
      var elapsed = Duration.zero;
      final start = DateTime(2026, 12, 20, 10, 0, 5, 500);
      final ticks = <DateTime>[];
      final sub = alignedSecondTicks(
        now: () => start.add(elapsed),
      ).listen(ticks.add);
      await tester.pump();
      unawaited(sub.cancel());
      await tester.pump();
      final count = ticks.length;
      for (var i = 0; i < 2000; i++) {
        elapsed += const Duration(milliseconds: 1);
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(ticks.length, count);
    });

    testWidgets('a timer that fires a few ms early does not repeat the second '
        'that is ending', (tester) async {
      // The clock runs 0.3% slow against the timers, so each timer wakes a
      // few ms before the boundary and has to wait the rest out.
      final start = DateTime(2026, 12, 20, 10, 0, 5, 500);
      var elapsed = Duration.zero;
      DateTime now() => start.add(elapsed * 0.997);

      final ticks = <DateTime>[];
      final sub = alignedSecondTicks(now: now).listen(ticks.add);
      addTearDown(sub.cancel);
      await tester.pump();
      for (var i = 0; i < 3600; i++) {
        elapsed += const Duration(milliseconds: 1);
        await tester.pump(const Duration(milliseconds: 1));
      }
      final seconds = [for (final t in ticks.skip(1)) t.second];
      expect(seconds, [6, 7, 8, 9]);
      for (final tick in ticks.skip(1)) {
        expect(tick.millisecond, lessThan(10), reason: '$tick');
      }
    });

    testWidgets('a timer that fires almost a second late still emits the '
        'second it finds', (tester) async {
      final start = DateTime(2026, 12, 20, 10, 0, 5, 500);
      var elapsed = Duration.zero;
      final ticks = <DateTime>[];
      final sub = alignedSecondTicks(
        now: () => start.add(elapsed),
      ).listen(ticks.add);
      addTearDown(sub.cancel);
      await tester.pump();
      // The app stalls: the timer due at 6.000 runs when the clock reads
      // 6.950, a time that looks like "just before the next second".
      elapsed = const Duration(milliseconds: 1450);
      await tester.pump(const Duration(milliseconds: 600));
      expect(ticks.last.second, 6);
      expect(ticks.last.millisecond, 950);
    });

    testWidgets('a clock set back is followed, not ignored', (tester) async {
      final start = DateTime(2026, 12, 20, 10, 0, 5, 500);
      var elapsed = Duration.zero;
      final ticks = <DateTime>[];
      final sub = alignedSecondTicks(
        now: () => start.add(elapsed),
      ).listen(ticks.add);
      addTearDown(sub.cancel);
      await tester.pump();
      // Set back by 30 s before the next timer fires.
      elapsed = const Duration(seconds: -30);
      await tester.pump(const Duration(milliseconds: 600));
      expect(ticks.last.second, 35);
    });
  });
}
