import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/persistence/mutation_queue_notifier.dart';
import 'package:session_timer/features/notifications/advance_notification_settings.dart';
import 'package:session_timer/features/schedule/session_event.dart';
import 'package:shared_preferences/shared_preferences.dart';

const advanceNotificationSettingsJsonKey = 'advance_notification_settings_json';

final advanceNotificationSettingsControllerProvider =
    AsyncNotifierProvider<
      AdvanceNotificationSettingsController,
      AdvanceNotificationSettings
    >(AdvanceNotificationSettingsController.new);

class AdvanceNotificationSettingsController
    extends MutationQueueNotifier<AdvanceNotificationSettings> {
  @override
  @protected
  AdvanceNotificationSettings get initialValue =>
      const AdvanceNotificationSettings();

  @override
  @protected
  String get persistenceFailureMessage =>
      'SharedPreferences reported failure to persist '
      '$advanceNotificationSettingsJsonKey';

  @override
  @protected
  Future<AdvanceNotificationSettings> loadInitial(
    SharedPreferences prefs,
  ) async {
    final raw = prefs.getString(advanceNotificationSettingsJsonKey);
    if (raw == null) return initialValue;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AdvanceNotificationSettings.fromJson(decoded);
      }
    } on FormatException catch (e) {
      debugPrint('AdvanceNotificationSettingsController: bad JSON: $e');
    }
    return initialValue;
  }

  @override
  @protected
  Future<bool> persist(
    SharedPreferences prefs,
    AdvanceNotificationSettings value,
  ) => prefs.setString(
    advanceNotificationSettingsJsonKey,
    jsonEncode(value.toJson()),
  );

  Future<void> setTypeEnabled(
    SessionEventType type, {
    required bool enabled,
  }) => mutate((s) {
    final types = {...s.types};
    if (enabled) {
      types.add(type);
    } else {
      types.remove(type);
    }
    return s.copyWith(types: types);
  });

  Future<void> addDaysBefore(int days) => mutate(
    (s) =>
        s.copyWith(daysBefore: normalizeAdvanceDays([...s.daysBefore, days])),
  );

  Future<void> removeDaysBefore(int days) => mutate(
    (s) => s.copyWith(
      daysBefore: s.daysBefore.where((d) => d != days).toList(),
    ),
  );

  Future<void> setTime({required int hour, required int minute}) =>
      mutate((s) => s.copyWith(hour: hour, minute: minute));
}
