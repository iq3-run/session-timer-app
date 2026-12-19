import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/persistence/mutation_queue_notifier.dart';
import 'package:session_timer/features/analog_clock/analog_clock_settings.dart';
import 'package:session_timer/features/analog_clock/dial_arcs.dart';
import 'package:shared_preferences/shared_preferences.dart';

const analogClockJsonKey = 'analog_clock_json';

final analogClockControllerProvider =
    AsyncNotifierProvider<AnalogClockController, AnalogClockSettings>(
      AnalogClockController.new,
    );

/// The persisted analog clock settings. Unreadable stored data falls back to
/// the defaults (field by field, see [AnalogClockSettings.fromJson]).
class AnalogClockController extends MutationQueueNotifier<AnalogClockSettings> {
  @override
  @protected
  AnalogClockSettings get initialValue => const AnalogClockSettings();

  @override
  @protected
  String get persistenceFailureMessage =>
      'SharedPreferences reported failure to persist $analogClockJsonKey';

  @override
  @protected
  Future<AnalogClockSettings> loadInitial(SharedPreferences prefs) async {
    final raw = prefs.get(analogClockJsonKey);
    if (raw is! String) return const AnalogClockSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AnalogClockSettings.fromJson(decoded);
      }
    } on FormatException {
      // Fall through to the defaults.
    }
    return const AnalogClockSettings();
  }

  Future<void> setEnabled({required bool enabled}) =>
      mutate((s) => s.copyWith(enabled: enabled));

  Future<void> setFilled(DialSource source, {required bool filled}) => mutate(
    (s) => s.withStyle(source, s.styleOf(source).copyWith(filled: filled)),
  );

  Future<void> setColor(DialSource source, int color) => mutate(
    (s) => s.withStyle(source, s.styleOf(source).copyWith(color: color)),
  );

  @override
  @protected
  Future<bool> persist(SharedPreferences prefs, AnalogClockSettings value) =>
      prefs.setString(analogClockJsonKey, jsonEncode(value.toJson()));
}
