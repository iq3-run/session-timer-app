import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/persistence/mutation_queue_notifier.dart';
import 'package:session_timer/features/auto_dim/auto_dim_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

const autoDimSettingsJsonKey = 'auto_dim_settings_json';

final autoDimSettingsControllerProvider =
    AsyncNotifierProvider<AutoDimSettingsController, AutoDimSettings>(
      AutoDimSettingsController.new,
    );

/// The persisted auto-dim settings. OFF by default. Applying them to the
/// screen is `AutoDimController`'s and `AutoDimScheduler`'s job.
class AutoDimSettingsController extends MutationQueueNotifier<AutoDimSettings> {
  @override
  @protected
  AutoDimSettings get initialValue => const AutoDimSettings();

  @override
  @protected
  String get persistenceFailureMessage =>
      'SharedPreferences reported failure to persist $autoDimSettingsJsonKey';

  /// Missing or corrupt data degrades to the defaults.
  @override
  @protected
  Future<AutoDimSettings> loadInitial(SharedPreferences prefs) async {
    final raw = prefs.get(autoDimSettingsJsonKey);
    if (raw is! String) return const AutoDimSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return const AutoDimSettings();
      return AutoDimSettings.fromJson(decoded);
    } on FormatException {
      return const AutoDimSettings();
    }
  }

  Future<void> setEnabled({required bool enabled}) =>
      mutate((s) => s.copyWith(enabled: enabled));

  /// Out-of-range values are ignored: the settings UI only passes valid
  /// ones, and this is the defensive second layer.
  Future<void> setDelaySeconds(int seconds) {
    if (seconds < minAutoDimDelaySeconds || seconds > maxAutoDimDelaySeconds) {
      return Future.value();
    }
    return mutate((s) => s.copyWith(delaySeconds: seconds));
  }

  Future<void> setLeadSeconds(int seconds) {
    if (seconds < minAutoDimLeadSeconds || seconds > maxAutoDimLeadSeconds) {
      return Future.value();
    }
    return mutate((s) => s.copyWith(leadSeconds: seconds));
  }

  @override
  @protected
  Future<bool> persist(SharedPreferences prefs, AutoDimSettings value) =>
      prefs.setString(autoDimSettingsJsonKey, jsonEncode(value.toJson()));
}
