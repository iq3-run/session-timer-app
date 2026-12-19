import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/persistence/mutation_queue_notifier.dart';
import 'package:session_timer/features/minutes_later/minutes_later_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const minutesLaterJsonKey = 'minutes_later_json';

final minutesLaterControllerProvider =
    AsyncNotifierProvider<MinutesLaterController, MinutesLaterSettings>(
      MinutesLaterController.new,
    );

/// The persisted "○分後の時刻" settings. Unreadable stored data falls back
/// to the defaults rather than leaving the panel without a value.
class MinutesLaterController
    extends MutationQueueNotifier<MinutesLaterSettings> {
  @override
  @protected
  MinutesLaterSettings get initialValue => const MinutesLaterSettings();

  @override
  @protected
  String get persistenceFailureMessage =>
      'SharedPreferences reported failure to persist $minutesLaterJsonKey';

  @override
  @protected
  Future<MinutesLaterSettings> loadInitial(SharedPreferences prefs) async {
    final raw = prefs.get(minutesLaterJsonKey);
    if (raw is! String) return const MinutesLaterSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return MinutesLaterSettings.tryFromJson(decoded) ??
            const MinutesLaterSettings();
      }
    } on FormatException {
      // Fall through to the default.
    }
    return const MinutesLaterSettings();
  }

  Future<void> setMinutes(int minutes) =>
      mutate((s) => s.copyWith(minutes: minutes));

  /// Adds [delta] (negative to subtract) to the current minutes, clamped to
  /// the allowed range. Relative to the latest value, so quick repeated taps
  /// each count.
  Future<void> addMinutes(int delta) =>
      mutate((s) => s.copyWith(minutes: s.minutes + delta));

  Future<void> setRoundUpToFive({required bool roundUp}) =>
      mutate((s) => s.copyWith(roundUpToFive: roundUp));

  @override
  @protected
  Future<bool> persist(SharedPreferences prefs, MinutesLaterSettings value) =>
      prefs.setString(minutesLaterJsonKey, jsonEncode(value.toJson()));
}
