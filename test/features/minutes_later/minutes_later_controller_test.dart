import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/minutes_later/minutes_later_controller.dart';
import 'package:session_timer/features/minutes_later/minutes_later_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

ProviderContainer _container() {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('MinutesLaterController', () {
    test('uses the defaults when nothing is stored', () async {
      SharedPreferences.setMockInitialValues({});
      final s = await _container().read(minutesLaterControllerProvider.future);

      expect(s.minutes, defaultMinutesLater);
      expect(s.roundUpToFive, isFalse);
    });

    test('falls back to the defaults for unreadable data', () async {
      for (final raw in <Object>[
        'nope',
        '[1]',
        jsonEncode({'minutes': 0, 'roundUpToFive': true}),
        jsonEncode({'minutes': maxMinutesLater + 1, 'roundUpToFive': true}),
        jsonEncode({'minutes': '10', 'roundUpToFive': true}),
        jsonEncode({'minutes': 10}),
        3,
      ]) {
        SharedPreferences.setMockInitialValues({minutesLaterJsonKey: raw});
        final s = await _container().read(
          minutesLaterControllerProvider.future,
        );

        expect(s.minutes, defaultMinutesLater, reason: '$raw');
        expect(s.roundUpToFive, isFalse, reason: '$raw');
      }
    });

    test('changes are saved and read back', () async {
      SharedPreferences.setMockInitialValues({});
      final first = _container();
      await first.read(minutesLaterControllerProvider.future);
      final notifier = first.read(minutesLaterControllerProvider.notifier);
      await notifier.setMinutes(25);
      await notifier.setRoundUpToFive(roundUp: true);

      final s = await _container().read(minutesLaterControllerProvider.future);
      expect(s.minutes, 25);
      expect(s.roundUpToFive, isTrue);
    });

    test('addMinutes is relative to the latest value', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _container();
      await container.read(minutesLaterControllerProvider.future);
      final notifier = container.read(minutesLaterControllerProvider.notifier);

      // Not awaited in between: each must still count.
      await Future.wait([
        notifier.addMinutes(1),
        notifier.addMinutes(1),
        notifier.addMinutes(-3),
      ]);

      expect(
        container.read(minutesLaterControllerProvider).value!.minutes,
        defaultMinutesLater - 1,
      );
    });

    test('minutes are kept within the allowed range', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _container();
      await container.read(minutesLaterControllerProvider.future);
      final notifier = container.read(minutesLaterControllerProvider.notifier);

      await notifier.setMinutes(0);
      expect(
        container.read(minutesLaterControllerProvider).value!.minutes,
        minMinutesLater,
      );
      await notifier.setMinutes(maxMinutesLater + 50);
      expect(
        container.read(minutesLaterControllerProvider).value!.minutes,
        maxMinutesLater,
      );
    });
  });
}
