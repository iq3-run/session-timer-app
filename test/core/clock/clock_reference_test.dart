import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/core/clock/clock_reference.dart';

const _reference = ClockReference(
  serverMs: earliestPlausibleEpochMs + 5000,
  elapsedMs: 100,
  deviceMs: earliestPlausibleEpochMs,
  bootCount: 3,
  host: 'ntp.example.com',
);

void main() {
  group('ClockReference.offsetAt', () {
    test('follows a change of the device clock during the same boot', () {
      expect(
        _reference.offsetAt(
          deviceMs: _reference.deviceMs + 1000 + 3600000,
          elapsedMs: 1100,
        ),
        5000 - 3600000,
      );
    });

    test('is the saved offset when the count since boot went back', () {
      expect(
        _reference.offsetAt(deviceMs: _reference.deviceMs + 99, elapsedMs: 50),
        5000,
      );
    });
  });

  group('ClockReference.tryDecode', () {
    test('reads back what encode wrote, in the same boot', () {
      final decoded = ClockReference.tryDecode(
        _reference.encode(),
        bootCount: 3,
      )!;

      expect(decoded.encode(), _reference.encode());
      expect(decoded.isSameBoot, isTrue);
    });

    for (final (name, now) in [('another boot', 4), ('no boot count', null)]) {
      test('uses the saved offset after $name', () {
        final decoded = ClockReference.tryDecode(
          _reference.encode(),
          bootCount: now,
        )!;

        expect(decoded.isSameBoot, isFalse);
        expect(decoded.offsetAt(deviceMs: 42, elapsedMs: 999999), 5000);
      });
    }

    test('does not take two missing boot counts for the same boot', () {
      const withoutBoot = ClockReference(
        serverMs: earliestPlausibleEpochMs,
        elapsedMs: 1,
        deviceMs: 1,
        bootCount: null,
        host: 'h',
      );

      final decoded = ClockReference.tryDecode(
        withoutBoot.encode(),
        bootCount: null,
      )!;

      expect(decoded.isSameBoot, isFalse);
    });

    for (final text in [
      '',
      '{',
      '[]',
      '{}',
      '{"server":"x","elapsed":1,"device":1,"host":"h"}',
      '{"server":1,"elapsed":1,"device":1,"host":"h"}',
    ]) {
      test('refuses "$text"', () {
        expect(ClockReference.tryDecode(text, bootCount: 3), isNull);
      });
    }
  });
}
