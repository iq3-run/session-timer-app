import 'package:session_timer/features/home_widget/home_widget_gateway.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _legacyAppTimingKeys = ['stopwatch_state_json', 'timer_state_json'];

const _legacyWidgetTimingKeys = [
  'stopwatch_accumulated_ms',
  'stopwatch_running_since_epoch_ms',
  'timer_target_epoch_ms',
];

/// Deletes the timer and stopwatch state the timing store replaced. Both old
/// locations are included in Android's backup, so a leftover running state
/// could otherwise reappear on another device.
///
/// Best-effort: nothing reads these keys, so a failure only leaves them for
/// the next launch.
Future<void> removeLegacyTimingState(HomeWidgetGateway widgets) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait(_legacyAppTimingKeys.map(prefs.remove));
    for (final key in _legacyWidgetTimingKeys) {
      await widgets.saveWidgetData(key, null);
    }
  } on Exception {
    // Expected without widget storage (iOS); nothing reads these keys.
  }
}
