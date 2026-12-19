import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/features/auto_dim/auto_dim_settings.dart';
import 'package:session_timer/features/auto_dim/auto_dim_settings_controller.dart';
import 'package:session_timer/features/auto_dim/should_dim.dart';
import 'package:session_timer/features/flash/flash_event_candidates.dart';

final autoDimControllerProvider = NotifierProvider<AutoDimController, bool>(
  AutoDimController.new,
);

/// Whether the screen is dimmed right now. Re-evaluated on every clock tick
/// and whenever the settings or the scheduled flashes change; a touch
/// ([recordActivity]) brightens it at once and restarts the count.
class AutoDimController extends Notifier<bool> {
  DateTime? _lastActivity;

  @override
  bool build() {
    final settings =
        ref.watch(autoDimSettingsControllerProvider).value ??
        const AutoDimSettings();
    final now =
        ref.watch(nowProvider).value ?? ref.read(correctedNowProvider)();
    final events = ref.watch(flashEventCandidatesProvider);
    // The app opening counts as activity.
    final lastActivity = _lastActivity ??= now;
    return shouldDim(
      settings: settings,
      now: now,
      lastActivity: lastActivity,
      events: events,
    );
  }

  /// A touch, or coming back to the app.
  void recordActivity() {
    _lastActivity = ref.read(correctedNowProvider)();
    state = false;
  }
}
