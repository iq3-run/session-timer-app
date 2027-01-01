import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';
import 'package:session_timer/features/completion/completion_time_controller.dart';
import 'package:session_timer/features/flash/flash_event.dart';
import 'package:session_timer/features/flash/flash_points_controller.dart';
import 'package:session_timer/features/notifications/advance_notification_events.dart';
import 'package:session_timer/features/notifications/advance_notification_settings.dart';
import 'package:session_timer/features/notifications/advance_notification_settings_controller.dart';
import 'package:session_timer/features/schedule/session_event_controller.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';
import 'package:session_timer/features/timing/timing_controller.dart';

/// The full set of instants that should get a scheduled device
/// notification — the three sources `FlashQueueController` animates plus
/// the session schedule's "N days before" notices, but without any
/// window/firing logic: this only changes when a source's state does, not on every clock tick, since scheduling is done up front
/// rather than at fire time.
///
/// Null until every flash source has a value (loaded from storage), and until
/// the schedule and its notice settings have finished loading. A flash source
/// that is still loading — or whose first load failed — would otherwise read as
/// "nothing scheduled", and rescheduling on that would cancel the
/// notifications already registered. A source whose later save failed keeps
/// its last good value, so it does not hold this back.
final notificationCandidateEventsProvider = Provider<List<FlashEvent>?>((ref) {
  final completionAsync = ref.watch(completionTimeControllerProvider);
  final targetsAsync = ref.watch(timeTargetsControllerProvider);
  final timingAsync = ref.watch(timingControllerProvider);
  // Watched so that the timer's instants follow a new offset. In whole
  // seconds: a sync's jitter is not worth registering every alarm again.
  ref.watch(ntpOffsetMsProvider.select((ms) => ms ~/ 1000));
  final flashPointsAsync = ref.watch(flashPointsControllerProvider);
  final scheduleAsync = ref.watch(sessionEventsProvider);
  final advanceAsync = ref.watch(advanceNotificationSettingsControllerProvider);
  if (!completionAsync.hasValue ||
      !targetsAsync.hasValue ||
      !flashPointsAsync.hasValue ||
      _isPending(timingAsync) ||
      _isPending(scheduleAsync) ||
      _isPending(advanceAsync)) {
    return null;
  }
  final completion = completionAsync.value;
  final targets = targetsAsync.value ?? const [];
  final timing = timingAsync.value;
  // The scheduler takes the offset off again, which leaves "device clock plus
  // the time remaining".
  final timer = timing?.timerAt(ref.read(correctedNowProvider)());
  final flashPoints = flashPointsAsync.value ?? const [];
  final notifyMinutes = [
    for (final p in flashPoints)
      if (p.flashEnabled && p.notifyEnabled) p.minutes,
  ];
  return [
    ...completionFlashEvents(completion, notifyMinutes),
    ...targetFlashEvents(targets),
    ...timerFlashEvents(timer, idEpochMs: timing?.state.timer(1).deadlineT),
    ...advanceNotificationEvents(
      scheduleAsync.value ?? const [],
      advanceAsync.value ?? const AdvanceNotificationSettings(),
      ref.read(correctedNowProvider)(),
    ),
  ];
});

/// A source that failed to load only drops its own notifications; it must not
/// hold back the unrelated ones.
bool _isPending(AsyncValue<Object?> source) =>
    !source.hasValue && !source.hasError;
