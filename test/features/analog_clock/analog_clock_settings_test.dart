import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/analog_clock/analog_clock_controller.dart';
import 'package:session_timer/features/analog_clock/analog_clock_settings.dart';
import 'package:session_timer/features/analog_clock/dial_arcs.dart';
import 'package:shared_preferences/shared_preferences.dart';

ProviderContainer _container() {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('AnalogClockSettings', () {
    test(
      'defaults: filled, completion and timer green, stopwatch blue',
      () {
        const s = AnalogClockSettings();

        expect(s.completion.filled, isTrue);
        expect(s.completion.color, 0xFF34C759);
        expect(s.timer.color, 0xFF34C759);
        expect(s.stopwatch.color, 0xFF0A84FF);
      },
    );

    test('round-trips through JSON', () {
      final s = const AnalogClockSettings().withStyle(
        DialSource.timer,
        const DialSourceStyle(color: 0xFFFF3B30, filled: false),
      );

      final back = AnalogClockSettings.fromJson(s.toJson());

      expect(back.timer.color, 0xFFFF3B30);
      expect(back.timer.filled, isFalse);
      expect(back.completion.color, s.completion.color);
    });

    test('a stored `enabled` from the old on/off switch is ignored', () {
      final s = AnalogClockSettings.fromJson({
        'enabled': true,
        'timer': {'color': 0xFFFF3B30, 'filled': false},
      });

      expect(s.timer.color, 0xFFFF3B30);
      expect(s.toJson().containsKey('enabled'), isFalse);
    });

    test('a bad field falls back to its default and keeps the rest', () {
      final s = AnalogClockSettings.fromJson({
        'completion': {'color': 'red', 'filled': true},
        'stopwatch': {'color': 0xFFFF3B30, 'filled': false},
        'timer': 5,
      });

      expect(s.completion.color, 0xFF34C759);
      expect(s.stopwatch.color, 0xFFFF3B30);
      expect(s.stopwatch.filled, isFalse);
      expect(s.timer.color, 0xFF34C759);
    });

    test('a colour outside ARGB range is rejected', () {
      expect(
        DialSourceStyle.tryFromJson({'color': -1, 'filled': true}),
        isNull,
      );
      expect(
        DialSourceStyle.tryFromJson({'color': 0x1FFFFFFFF, 'filled': true}),
        isNull,
      );
    });

    test('a stored colour is made opaque, so an arc can not vanish', () {
      final style = DialSourceStyle.tryFromJson({
        'color': 0x0034C759,
        'filled': true,
      });

      expect(style!.color, 0xFF34C759);
    });

    test('every palette colour has a name for screen readers', () {
      for (final color in analogClockPalette) {
        expect(analogClockColorNames[color], isNotEmpty);
      }
    });

    test('every offered colour is a valid ARGB value', () {
      for (final color in analogClockPalette) {
        expect(
          DialSourceStyle.tryFromJson({'color': color, 'filled': true}),
          isNotNull,
        );
      }
    });
  });

  group('AnalogClockController', () {
    test('uses the defaults when nothing is stored', () async {
      SharedPreferences.setMockInitialValues({});
      final s = await _container().read(analogClockControllerProvider.future);

      expect(s.timer.color, 0xFF34C759);
      expect(s.completion.filled, isTrue);
    });

    test('falls back to the defaults for unreadable data', () async {
      for (final raw in <Object>['nope', '[1]', 3]) {
        SharedPreferences.setMockInitialValues({analogClockJsonKey: raw});
        final s = await _container().read(analogClockControllerProvider.future);

        expect(s.timer.color, 0xFF34C759, reason: '$raw');
      }
    });

    test('changes are saved and read back', () async {
      SharedPreferences.setMockInitialValues({});
      final first = _container();
      await first.read(analogClockControllerProvider.future);
      final notifier = first.read(analogClockControllerProvider.notifier);
      await notifier.setFilled(DialSource.stopwatch, filled: false);
      await notifier.setColor(DialSource.completion, 0xFFAF52DE);

      final prefs = await SharedPreferences.getInstance();
      expect(
        jsonDecode(prefs.getString(analogClockJsonKey)!),
        isA<Map<String, dynamic>>(),
      );
      final s = await _container().read(analogClockControllerProvider.future);
      expect(s.stopwatch.filled, isFalse);
      expect(s.stopwatch.color, 0xFF0A84FF);
      expect(s.completion.color, 0xFFAF52DE);
      expect(s.timer.color, 0xFF34C759);
    });
  });
}
