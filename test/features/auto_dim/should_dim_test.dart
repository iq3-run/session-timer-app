import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/auto_dim/auto_dim_settings.dart';
import 'package:session_timer/features/auto_dim/should_dim.dart';
import 'package:session_timer/features/flash/flash_event.dart';

final _t0 = DateTime(2026, 12, 18, 10);

const _on = AutoDimSettings(enabled: true);

FlashEvent _flashEndingAt(DateTime instant) =>
    FlashEvent(id: 'e', instant: instant, label: 'x');

bool _dim(
  DateTime now, {
  AutoDimSettings settings = _on,
  DateTime? lastActivity,
  List<FlashEvent> events = const [],
}) => shouldDim(
  settings: settings,
  now: now,
  lastActivity: lastActivity ?? _t0,
  events: events,
);

void main() {
  group('shouldDim', () {
    test('never dims while disabled', () {
      expect(
        _dim(
          _t0.add(const Duration(hours: 1)),
          settings: const AutoDimSettings(),
        ),
        isFalse,
      );
    });

    test('dims once the delay has passed since the last activity', () {
      expect(_dim(_t0.add(const Duration(seconds: 14))), isFalse);
      expect(_dim(_t0.add(const Duration(seconds: 15))), isTrue);
    });

    test('later activity restarts the count', () {
      final touch = _t0.add(const Duration(seconds: 10));
      expect(
        _dim(_t0.add(const Duration(seconds: 20)), lastActivity: touch),
        isFalse,
      );
      expect(
        _dim(_t0.add(const Duration(seconds: 25)), lastActivity: touch),
        isTrue,
      );
    });

    test('is bright from the lead before a flash starts until it ends', () {
      // The flash ends at +60s, so it starts at +57s; lead 5s -> +52s.
      final events = [_flashEndingAt(_t0.add(const Duration(seconds: 60)))];

      expect(
        _dim(_t0.add(const Duration(seconds: 51)), events: events),
        isTrue,
      );
      expect(
        _dim(_t0.add(const Duration(seconds: 52)), events: events),
        isFalse,
      );
      expect(
        _dim(_t0.add(const Duration(seconds: 60)), events: events),
        isFalse,
      );
    });

    test('counts the delay again from the end of a flash', () {
      final events = [_flashEndingAt(_t0.add(const Duration(seconds: 60)))];

      expect(
        _dim(_t0.add(const Duration(seconds: 74)), events: events),
        isFalse,
      );
      expect(
        _dim(_t0.add(const Duration(seconds: 75)), events: events),
        isTrue,
      );
    });

    test('a lead of 0 brightens exactly when the flash starts', () {
      const settings = AutoDimSettings(enabled: true, leadSeconds: 0);
      final events = [_flashEndingAt(_t0.add(const Duration(seconds: 60)))];

      expect(
        _dim(
          _t0.add(const Duration(seconds: 56)),
          settings: settings,
          events: events,
        ),
        isTrue,
      );
      expect(
        _dim(
          _t0.add(const Duration(seconds: 57)),
          settings: settings,
          events: events,
        ),
        isFalse,
      );
    });

    test('flashes that are still far ahead do not keep it bright', () {
      final events = [_flashEndingAt(_t0.add(const Duration(minutes: 30)))];

      expect(
        _dim(_t0.add(const Duration(seconds: 20)), events: events),
        isTrue,
      );
    });
  });
}
