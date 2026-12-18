import 'package:session_timer/features/auto_dim/auto_dim_settings.dart';
import 'package:session_timer/features/flash/flash_event.dart';

/// Whether the screen should be dimmed at [now].
///
/// Never while disabled, and never from [FlashEvent.windowStart] minus
/// `leadSeconds` until the flash's [FlashEvent.instant]: the screen is
/// brightened ahead of a flash. Otherwise it dims once `delaySeconds` have
/// passed since the latest activity — the last touch ([lastActivity]) or
/// the end of the latest flash that is already over, whichever is later —
/// so the count restarts after a flash.
bool shouldDim({
  required AutoDimSettings settings,
  required DateTime now,
  required DateTime lastActivity,
  required List<FlashEvent> events,
}) {
  if (!settings.enabled) return false;

  final lead = Duration(seconds: settings.leadSeconds);
  var activityAt = lastActivity;
  for (final event in events) {
    final brightenAt = event.windowStart.subtract(lead);
    if (!now.isBefore(brightenAt) && !now.isAfter(event.instant)) return false;
    if (!event.instant.isAfter(now) && event.instant.isAfter(activityAt)) {
      activityAt = event.instant;
    }
  }
  return now.difference(activityAt) >= Duration(seconds: settings.delaySeconds);
}
