import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';
import 'package:session_timer/features/completion/completion_time_controller.dart';
import 'package:session_timer/features/flash/flash_event.dart';
import 'package:session_timer/features/flash/flash_points_controller.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';
import 'package:session_timer/features/timing/timing_controller.dart';

/// Every flash that is currently scheduled, whatever its state (not yet
/// due, playing or already past): the same sources and filtering that
/// `FlashQueueController` builds its queue from, without its played/merged
/// bookkeeping. For readers that only need to know *when* flashes happen,
/// such as the auto-dim feature.
final flashEventCandidatesProvider = Provider<List<FlashEvent>>((ref) {
  final completion = ref.watch(completionTimeControllerProvider).value;
  final targets = ref.watch(timeTargetsControllerProvider).value ?? const [];
  final timing = ref.watch(timingControllerProvider).value;
  // Watched so that the timer's instants follow a new offset. In whole
  // seconds: a sync's jitter is not worth registering every alarm again.
  ref.watch(ntpOffsetMsProvider.select((ms) => ms ~/ 1000));
  final timer = timing?.timerAt(ref.read(correctedNowProvider)());
  final flashPoints =
      ref.watch(flashPointsControllerProvider).value ?? const [];
  final flashEnabledMinutes = [
    for (final p in flashPoints)
      if (p.flashEnabled) p.minutes,
  ];
  return [
    ...completionFlashEvents(completion, flashEnabledMinutes),
    ...targetFlashEvents(targets),
    ...timerFlashEvents(timer, idEpochMs: timing?.state.timer(1).deadlineT),
  ];
});
