import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/persistence/mutation_queue_notifier.dart';
import 'package:session_timer/core/timing/timing_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

const timerNamesJsonKey = 'timer_names_json';

const maxTimerNameLength = 20;

final timerNamesControllerProvider =
    AsyncNotifierProvider<TimerNamesController, Map<int, String>>(
      TimerNamesController.new,
    );

/// What timer [number] is called on screen and in notifications.
String timerTitle(Map<int, String>? names, int number) =>
    names?[number] ?? 'タイマー$number';

/// The names given to timers, by number. A timer without one is absent. A name
/// outlives its panel, so adding the same number again brings it back.
class TimerNamesController extends MutationQueueNotifier<Map<int, String>> {
  @override
  @protected
  Map<int, String> get initialValue => const {};

  @override
  @protected
  String get persistenceFailureMessage =>
      'SharedPreferences reported failure to persist $timerNamesJsonKey';

  @override
  @protected
  Future<Map<int, String>> loadInitial(SharedPreferences prefs) async {
    final raw = prefs.get(timerNamesJsonKey);
    if (raw is! String) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return {
          for (var number = 1; number <= maxTimers; number++)
            number: ?_cleaned(decoded['$number']),
        };
      }
    } on FormatException {
      // Fall through to no names.
    }
    return const {};
  }

  /// Blank goes back to the number.
  Future<void> setName(int number, String name) => mutate(
    (names) => {
      for (final MapEntry(:key, :value) in names.entries)
        if (key != number) key: value,
      number: ?_cleaned(name),
    },
  );

  @override
  @protected
  Future<bool> persist(SharedPreferences prefs, Map<int, String> value) =>
      prefs.setString(
        timerNamesJsonKey,
        jsonEncode({
          for (final MapEntry(:key, :value) in value.entries) '$key': value,
        }),
      );
}

/// [name] as it may be shown, or null when nothing is left of it. Counted in
/// characters as the text field does, so that an emoji is never cut in half.
String? _cleaned(Object? name) {
  if (name is! String) return null;
  final cleaned = name
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .characters
      .take(maxTimerNameLength)
      .toString()
      .trim();
  return cleaned.isEmpty ? null : cleaned;
}
