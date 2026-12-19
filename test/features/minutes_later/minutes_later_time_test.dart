import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/minutes_later/minutes_later_time.dart';

DateTime _t(int h, int m, [int s = 0]) => DateTime(2026, 12, 19, h, m, s);

void main() {
  group('minutesLaterTime (1-minute steps)', () {
    test('adds the minutes as they are', () {
      expect(
        minutesLaterTime(_t(1, 20), 10, roundUpToFive: false),
        _t(1, 30),
      );
      expect(
        minutesLaterTime(_t(1, 21), 10, roundUpToFive: false),
        _t(1, 31),
      );
    });

    test('drops the seconds first', () {
      expect(
        minutesLaterTime(_t(1, 25, 59), 5, roundUpToFive: false),
        _t(1, 30),
      );
    });

    test('drops seconds, milliseconds and microseconds', () {
      expect(
        minutesLaterTime(
          DateTime(2026, 12, 19, 1, 25, 59, 999, 999),
          5,
          roundUpToFive: false,
        ),
        _t(1, 30),
      );
    });

    test('keeps a UTC time UTC', () {
      final result = minutesLaterTime(
        DateTime.utc(2026, 12, 19, 1, 21, 40),
        10,
        roundUpToFive: true,
      );

      expect(result, DateTime.utc(2026, 12, 19, 1, 35));
      expect(result.isUtc, isTrue);
    });

    test('carries over the hour and the day', () {
      expect(
        minutesLaterTime(_t(1, 55), 10, roundUpToFive: false),
        _t(2, 5),
      );
      expect(
        minutesLaterTime(_t(23, 55), 10, roundUpToFive: false),
        DateTime(2026, 12, 20, 0, 5),
      );
    });
  });

  group('minutesLaterTime (round up to 5 minutes)', () {
    test('1:26 to 1:30 all become 1:30, and 1:30 stays', () {
      for (final minute in [26, 27, 28, 29, 30]) {
        expect(
          minutesLaterTime(_t(1, minute), 0, roundUpToFive: true),
          _t(1, 30),
          reason: '1:$minute',
        );
      }
      expect(
        minutesLaterTime(_t(1, 31), 0, roundUpToFive: true),
        _t(1, 35),
      );
    });

    test('rounds after adding the minutes', () {
      expect(minutesLaterTime(_t(1, 21), 10, roundUpToFive: true), _t(1, 35));
      expect(minutesLaterTime(_t(1, 20), 10, roundUpToFive: true), _t(1, 30));
    });

    test('seconds do not push an exact multiple up', () {
      // 1:25:30 + 0 → seconds dropped → 1:25, already a multiple of five.
      expect(
        minutesLaterTime(_t(1, 25, 30), 0, roundUpToFive: true),
        _t(1, 25),
      );
    });

    test('rounds up across the hour', () {
      expect(minutesLaterTime(_t(1, 56), 0, roundUpToFive: true), _t(2, 0));
    });
  });
}
