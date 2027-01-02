import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/minutes_later/minutes_later_controller.dart';
import 'package:session_timer/features/minutes_later/minutes_later_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _FlakyStore extends InMemorySharedPreferencesStore {
  _FlakyStore() : super.empty();

  bool failWrites = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) =>
      failWrites ? Future.value(false) : super.setValue(valueType, key, value);
}

ProviderContainer _container() {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('MinutesLaterController', () {
    test('uses the defaults when nothing is stored', () async {
      SharedPreferences.setMockInitialValues({});
      final s = minutesLaterSettingsOf(
        await _container().read(minutesLaterControllerProvider.future),
        1,
      );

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
        final s = minutesLaterSettingsOf(
          await _container().read(
            minutesLaterControllerProvider.future,
          ),
          1,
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
      await notifier.setMinutes(1, 25);
      await notifier.setRoundUpToFive(1, roundUp: true);

      final s = minutesLaterSettingsOf(
        await _container().read(minutesLaterControllerProvider.future),
        1,
      );
      expect(s.minutes, 25);
      expect(s.roundUpToFive, isTrue);
    });

    test(
      "settings saved when there was one panel are the first one's",
      () async {
        SharedPreferences.setMockInitialValues({
          minutesLaterJsonKey: '{"minutes":25,"roundUpToFive":true}',
        });
        final panels = await _container().read(
          minutesLaterControllerProvider.future,
        );

        expect(panels.keys, [1]);
        expect(panels[1]!.minutes, 25);
        expect(panels[1]!.roundUpToFive, isTrue);
        expect(minutesLaterSettingsOf(panels, 2).minutes, defaultMinutesLater);
      },
    );

    test(
      'each panel is saved on its own, the first as it always was',
      () async {
        SharedPreferences.setMockInitialValues({});
        final notifier = _container().read(
          minutesLaterControllerProvider.notifier,
        );
        await notifier.setMinutes(3, 45);
        await notifier.setRoundUpToFive(3, roundUp: true);
        await notifier.setMinutes(1, 20);

        final prefs = await SharedPreferences.getInstance();
        expect(jsonDecode(prefs.getString(minutesLaterJsonKey)!), {
          'minutes': 20,
          'roundUpToFive': false,
          'others': {
            '3': {'minutes': 45, 'roundUpToFive': true},
          },
        });
        final panels = await _container().read(
          minutesLaterControllerProvider.future,
        );
        expect(panels[1]!.minutes, 20);
        expect(panels[3]!.minutes, 45);
        expect(panels[3]!.roundUpToFive, isTrue);
      },
    );

    test('a change after a failed save keeps the other panels', () async {
      final previousStore = SharedPreferencesStorePlatform.instance;
      addTearDown(
        () => SharedPreferencesStorePlatform.instance = previousStore,
      );
      SharedPreferences.setMockInitialValues({});
      final store = _FlakyStore();
      SharedPreferencesStorePlatform.instance = store;
      final container = _container();
      final notifier = container.read(minutesLaterControllerProvider.notifier);
      await notifier.setMinutes(2, 30);

      store.failWrites = true;
      await notifier.setMinutes(3, 45);
      expect(container.read(minutesLaterControllerProvider).hasError, isTrue);
      store.failWrites = false;
      await notifier.setMinutes(1, 20);

      final panels = container.read(minutesLaterControllerProvider).value!;
      expect(panels.map((k, v) => MapEntry(k, v.minutes)), {2: 30, 1: 20});
    });

    test('an unreadable panel does not take the others with it', () async {
      SharedPreferences.setMockInitialValues({
        minutesLaterJsonKey: jsonEncode({
          'minutes': 0,
          'roundUpToFive': true,
          'others': {
            '2': {'minutes': 30, 'roundUpToFive': false},
            '3': 'nope',
            '4': {'minutes': 40, 'roundUpToFive': false},
          },
        }),
      });
      final panels = await _container().read(
        minutesLaterControllerProvider.future,
      );

      expect(panels.keys, [2]);
      expect(panels[2]!.minutes, 30);
    });

    test('addMinutes is relative to the latest value', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _container();
      await container.read(minutesLaterControllerProvider.future);
      final notifier = container.read(minutesLaterControllerProvider.notifier);

      // Not awaited in between: each must still count.
      await Future.wait([
        notifier.addMinutes(1, 1),
        notifier.addMinutes(1, 1),
        notifier.addMinutes(1, -3),
      ]);

      expect(
        container.read(minutesLaterControllerProvider).value![1]!.minutes,
        defaultMinutesLater - 1,
      );
    });

    test('minutes are kept within the allowed range', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _container();
      await container.read(minutesLaterControllerProvider.future);
      final notifier = container.read(minutesLaterControllerProvider.notifier);

      await notifier.setMinutes(1, 0);
      expect(
        container.read(minutesLaterControllerProvider).value![1]!.minutes,
        minMinutesLater,
      );
      await notifier.setMinutes(1, maxMinutesLater + 50);
      expect(
        container.read(minutesLaterControllerProvider).value![1]!.minutes,
        maxMinutesLater,
      );
    });
  });
}
