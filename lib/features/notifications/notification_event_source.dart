import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';
import 'package:session_timer/core/timing/timing_state.dart';
import 'package:session_timer/features/completion/completion_time_controller.dart';
import 'package:session_timer/features/flash/flash_event.dart';
import 'package:session_timer/features/flash/flash_points_controller.dart';
import 'package:session_timer/features/notifications/advance_notification_events.dart';
import 'package:session_timer/features/notifications/advance_notification_settings.dart';
import 'package:session_timer/features/notifications/advance_notification_settings_controller.dart';
import 'package:session_timer/features/schedule/session_event_controller.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';
import 'package:session_timer/features/timer/timer_names_controller.dart';
import 'package:session_timer/features/timing/timing_controller.dart';
import 'package:session_timer/features/timing/timing_view.dart';

/// The full set of instants that should get a scheduled device
/// notification — the three sources `FlashQueueController` animates plus
/// the session schedule's "N days before" notices, but without any
/// window/firing logic: this only changes when a source's state does, not on every clock tick, since scheduling is done up front
/// rather than at fire time.
///
/// Null until every flash source has a value (loaded from storage), and until
/// the schedule, its notice settings and the timers' names have finished
/// loading. A flash source
/// that is still loading — or whose first load failed — would otherwise read as
/// "nothing scheduled", and rescheduling on that would cancel the
/// notifications already registered. A source whose later save failed keeps
/// its last good value, so it does not hold this back. Nor does stored timing
/// data that cannot be used: there is no timer left to keep a notice for.
final notificationCandidateEventsProvider = Provider<List<FlashEvent>?>((ref) {
  final completionAsync = ref.watch(completionTimeControllerProvider);
  final targetsAsync = ref.watch(timeTargetsControllerProvider);
  // Only what moves the timers' instants: registering again drops a late
  // notification that has not been delivered yet.
  final timing = ref.watch(timingControllerProvider.select(_timerInstants));
  // Watched so that the timers' instants follow a new offset. In whole
  // seconds: a sync's jitter is not worth registering every alarm again.
  ref.watch(ntpOffsetMsProvider.select((ms) => ms ~/ 1000));
  final timerNamesAsync = ref.watch(timerNamesControllerProvider);
  final flashPointsAsync = ref.watch(flashPointsControllerProvider);
  final scheduleAsync = ref.watch(sessionEventsProvider);
  final advanceAsync = ref.watch(advanceNotificationSettingsControllerProvider);
  if (!completionAsync.hasValue ||
      !targetsAsync.hasValue ||
      !flashPointsAsync.hasValue ||
      timing.isPending ||
      _isPending(timerNamesAsync) ||
      _isPending(scheduleAsync) ||
      _isPending(advanceAsync)) {
    return null;
  }
  final completion = completionAsync.value;
  final targets = targetsAsync.value ?? const [];
  // The scheduler takes the offset off again, which leaves "device clock plus
  // the time remaining".
  final timerEvents = allTimerFlashEvents(
    ref.read(timingControllerProvider).value,
    ref.read(correctedNowProvider)(),
    names: timerNamesAsync.value,
  );
  final flashPoints = flashPointsAsync.value ?? const [];
  final notifyMinutes = [
    for (final p in flashPoints)
      if (p.flashEnabled && p.notifyEnabled) p.minutes,
  ];
  return [
    ...completionFlashEvents(completion, notifyMinutes),
    ...targetFlashEvents(targets),
    ...timerEvents,
    ...advanceNotificationEvents(
      scheduleAsync.value ?? const [],
      advanceAsync.value ?? const AdvanceNotificationSettings(),
      ref.read(correctedNowProvider)(),
    ),
  ];
});

/// The deadlines are joined into text because a list has no value equality.
({bool isPending, String deadlines, int base, int clockChanges}) _timerInstants(
  AsyncValue<TimingView> timing,
) => (
  isPending: !timing.hasValue && timing.error is! TimingUnavailableException,
  deadlines: [
    for (var number = 1; number <= maxTimers; number++)
      timing.value?.state.timer(number).deadlineT,
  ].join(','),
  base: timing.value?.base ?? 0,
  clockChanges: timing.value?.clockChanges ?? 0,
);

/// A source that failed to load only drops its own notifications; it must not
/// hold back the unrelated ones.
bool _isPending(AsyncValue<Object?> source) =>
    !source.hasValue && !source.hasError;
