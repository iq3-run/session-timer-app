import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/persistence/mutation_queue_notifier.dart';
import 'package:session_timer/features/minutes_later/minutes_later_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const minutesLaterJsonKey = 'minutes_later_json';

/// Under this key are the settings of the panels after the first, by number.
/// The first panel's own stay at the top level, where they were when there was
/// only one, so that an export can be read by an app of either version.
const _othersKey = 'others';

/// The settings of each "○分後の時刻" panel, by number.
typedef MinutesLaterPanels = Map<int, MinutesLaterSettings>;

final minutesLaterControllerProvider =
    AsyncNotifierProvider<MinutesLaterController, MinutesLaterPanels>(
      MinutesLaterController.new,
    );

/// What panel [number] is set to: the defaults until it has been changed.
MinutesLaterSettings minutesLaterSettingsOf(
  MinutesLaterPanels? panels,
  int number,
) => panels?[number] ?? const MinutesLaterSettings();

/// The persisted "○分後の時刻" settings. Unreadable stored data falls back to
/// the defaults, panel by panel. The settings outlive the panel, so adding the
/// same number again brings them back.
class MinutesLaterController extends MutationQueueNotifier<MinutesLaterPanels> {
  @override
  @protected
  MinutesLaterPanels get initialValue => const {};

  @override
  @protected
  String get persistenceFailureMessage =>
      'SharedPreferences reported failure to persist $minutesLaterJsonKey';

  @override
  @protected
  Future<MinutesLaterPanels> loadInitial(SharedPreferences prefs) async {
    final raw = prefs.get(minutesLaterJsonKey);
    if (raw is! String) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final others = decoded[_othersKey];
        return {
          1: ?_read(decoded),
          if (others is Map<String, dynamic>)
            for (var number = 2; number <= maxMinutesLaterPanels; number++)
              number: ?_read(others['$number']),
        };
      }
    } on FormatException {
      // Fall through to the defaults.
    }
    return const {};
  }

  MinutesLaterSettings? _read(Object? json) => json is Map<String, dynamic>
      ? MinutesLaterSettings.tryFromJson(json)
      : null;

  Future<void> setMinutes(int number, int minutes) =>
      _change(number, (s) => s.copyWith(minutes: minutes));

  /// Adds [delta] (negative to subtract) to the current minutes, clamped to
  /// the allowed range. Relative to the latest value, so quick repeated taps
  /// each count.
  Future<void> addMinutes(int number, int delta) =>
      _change(number, (s) => s.copyWith(minutes: s.minutes + delta));

  Future<void> setRoundUpToFive(int number, {required bool roundUp}) =>
      _change(number, (s) => s.copyWith(roundUpToFive: roundUp));

  Future<void> _change(
    int number,
    MinutesLaterSettings Function(MinutesLaterSettings) update,
  ) => mutate(
    (panels) => {
      ...panels,
      number: update(minutesLaterSettingsOf(panels, number)),
    },
  );

  @override
  @protected
  Future<bool> persist(SharedPreferences prefs, MinutesLaterPanels value) =>
      prefs.setString(
        minutesLaterJsonKey,
        jsonEncode({
          ...minutesLaterSettingsOf(value, 1).toJson(),
          _othersKey: {
            for (final MapEntry(:key, value: settings) in value.entries)
              if (key != 1) '$key': settings.toJson(),
          },
        }),
      );
}
