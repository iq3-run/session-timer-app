import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/analog_clock/dial_arcs.dart';

DateTime _t(int h, [int m = 0, int s = 0, int ms = 0]) =>
    DateTime(2026, 12, 19, h, m, s, ms);

DialArc _arcOn(List<DialArc> arcs, DialLayer layer) =>
    arcs.singleWhere((a) => a.layer == layer);

void main() {
  group('dialPosition', () {
    test('hour ring: 12 hours a turn, and 3:00 and 15:00 are the same', () {
      expect(dialPosition(_t(0), DialLayer.hour), 0);
      expect(dialPosition(_t(3), DialLayer.hour), closeTo(0.25, 1e-9));
      expect(dialPosition(_t(15), DialLayer.hour), closeTo(0.25, 1e-9));
      expect(dialPosition(_t(1, 30), DialLayer.hour), closeTo(1.5 / 12, 1e-9));
    });

    test('minute ring: an hour a turn, moving with the seconds', () {
      expect(dialPosition(_t(5, 30), DialLayer.minute), closeTo(0.5, 1e-9));
      expect(
        dialPosition(_t(5, 30, 30), DialLayer.minute),
        closeTo(30.5 / 60, 1e-9),
      );
    });

    test('second ring: a minute a turn, moving with the milliseconds', () {
      expect(dialPosition(_t(5, 7, 15), DialLayer.second), closeTo(0.25, 1e-9));
      expect(
        dialPosition(_t(5, 7, 15, 500), DialLayer.second),
        closeTo(15.5 / 60, 1e-9),
      );
    });
  });

  group('dialArcs', () {
    test('nothing for a span that is zero or negative', () {
      expect(
        dialArcs(now: _t(1), span: Duration.zero, remaining: true),
        isEmpty,
      );
      expect(
        dialArcs(
          now: _t(1),
          span: const Duration(seconds: -5),
          remaining: false,
        ),
        isEmpty,
      );
    });

    test('an hour or more is drawn on the hour ring only', () {
      final arcs = dialArcs(
        now: _t(11),
        span: const Duration(minutes: 90),
        remaining: true,
      );

      expect([for (final a in arcs) a.layer], [DialLayer.hour]);
      expect(arcs.single.start, closeTo(11 / 12, 1e-9));
      expect(arcs.single.sweep, closeTo(90 / 720, 1e-9));
    });

    test('under an hour, the minute ring joins in', () {
      // 12:30 completion seen from 12:00: half an hour left.
      final arcs = dialArcs(
        now: _t(12),
        span: const Duration(minutes: 30),
        remaining: true,
      );

      expect(
        [for (final a in arcs) a.layer],
        [
          DialLayer.hour,
          DialLayer.minute,
        ],
      );
      final minute = _arcOn(arcs, DialLayer.minute);
      expect(minute.start, closeTo(0, 1e-9));
      expect(minute.sweep, closeTo(0.5, 1e-9));
    });

    test('exactly an hour does not yet use the minute ring', () {
      final arcs = dialArcs(
        now: _t(1),
        span: const Duration(hours: 1),
        remaining: true,
      );

      expect([for (final a in arcs) a.layer], [DialLayer.hour]);
    });

    test('under a minute, the second ring joins in too (timer to 43 s)', () {
      // Now is 29 s past the minute; the timer ends 43 s later.
      final arcs = dialArcs(
        now: _t(1, 5, 29),
        span: const Duration(seconds: 43),
        remaining: true,
      );

      expect([for (final a in arcs) a.layer], DialLayer.values);
      final second = _arcOn(arcs, DialLayer.second);
      expect(second.start, closeTo(29 / 60, 1e-9));
      expect(second.sweep, closeTo(43 / 60, 1e-9));
    });

    test(
      'elapsed time runs from the start up to now (stopwatch from 15 s)',
      () {
        final arcs = dialArcs(
          now: _t(1, 5, 29),
          span: const Duration(seconds: 14),
          remaining: false,
        );

        final second = _arcOn(arcs, DialLayer.second);
        expect(second.start, closeTo(15 / 60, 1e-9));
        expect(second.sweep, closeTo(14 / 60, 1e-9));
      },
    );

    test('an elapsed arc wraps past 12 o clock', () {
      final arcs = dialArcs(
        now: _t(1, 5, 10),
        span: const Duration(seconds: 30),
        remaining: false,
      );

      final second = _arcOn(arcs, DialLayer.second);
      expect(second.start, closeTo(40 / 60, 1e-9));
      expect(second.sweep, closeTo(0.5, 1e-9));
    });

    test('an elapsed arc never starts at exactly 1.0', () {
      // Rounding can leave `here - sweep` a hair below zero.
      final arcs = dialArcs(
        now: _t(1, 0, 30),
        span: const Duration(seconds: 30),
        remaining: false,
      );

      for (final arc in arcs) {
        expect(arc.start, inInclusiveRange(0, 1));
        expect(arc.start, lessThan(1));
      }
    });

    test('a span longer than a ring turns is capped at one full turn', () {
      final arcs = dialArcs(
        now: _t(1),
        span: const Duration(hours: 20),
        remaining: true,
      );

      expect(arcs.single.layer, DialLayer.hour);
      expect(arcs.single.sweep, 1);
    });
  });
}
