import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/features/completion/completion_time_controller.dart';
import 'package:session_timer/features/flash/flash_event.dart';
import 'package:session_timer/features/flash/flash_points_controller.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';
import 'package:session_timer/features/timer/timer_controller.dart';

/// The full set of flash-point instants that should get a scheduled device
/// notification — the same three sources `FlashQueueController` animates,
/// but without any window/firing logic: this only changes when a source's
/// state does, not on every clock tick, since scheduling is done up front
/// rather than at fire time.
///
/// Null until every source has a value (loaded from storage). A source that
/// is still loading — or whose first load failed — would otherwise read as
/// "nothing scheduled", and rescheduling on that would cancel the
/// notifications already registered. A source whose later save failed keeps
/// its last good value, so it does not hold this back.
final notificationCandidateEventsProvider = Provider<List<FlashEvent>?>((ref) {
  final completionAsync = ref.watch(completionTimeControllerProvider);
  final targetsAsync = ref.watch(timeTargetsControllerProvider);
  final timerAsync = ref.watch(timerControllerProvider);
  final flashPointsAsync = ref.watch(flashPointsControllerProvider);
  if (!completionAsync.hasValue ||
      !targetsAsync.hasValue ||
      !timerAsync.hasValue ||
      !flashPointsAsync.hasValue) {
    return null;
  }
  final completion = completionAsync.value;
  final targets = targetsAsync.value ?? const [];
  final timer = timerAsync.value;
  final flashPoints = flashPointsAsync.value ?? const [];
  final notifyMinutes = [
    for (final p in flashPoints)
      if (p.flashEnabled && p.notifyEnabled) p.minutes,
  ];
  return [
    ...completionFlashEvents(completion, notifyMinutes),
    ...targetFlashEvents(targets),
    ...timerFlashEvents(timer),
  ];
});
