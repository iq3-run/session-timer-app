import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';
import 'package:session_timer/features/completion/completion_time_controller.dart';
import 'package:session_timer/features/home_widget/home_widget_sync_service.dart';
import 'package:session_timer/features/home_widget/next_time_target.dart';
import 'package:session_timer/features/home_widget/schedule_widget_rows.dart';
import 'package:session_timer/features/schedule/session_chain.dart';
import 'package:session_timer/features/schedule/session_event_controller.dart';
import 'package:session_timer/features/stopwatch/stopwatch_controller.dart';
import 'package:session_timer/features/stopwatch/stopwatch_state.dart';
import 'package:session_timer/features/targets/time_target.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';
import 'package:session_timer/features/timer/timer_controller.dart';
import 'package:session_timer/features/timer/timer_state.dart';

/// Mounted once at the app root, alongside `NotificationScheduler`. Pushes
/// stopwatch/next-target/completion/timer state to the Android home screen
/// widgets whenever it changes, plus once at startup so a widget already on
/// the home screen reflects whatever state exists by the time this widget
/// mounts. Kept as a widget rather than a `Notifier` for the same reason as
/// `NotificationScheduler`: the sync work is async and shouldn't run inside
/// a provider's synchronous `build()`.
///
/// Also handles the reverse direction: on app resume, reloads the
/// stopwatch/timer controllers from disk in case the stopwatch widget's
/// toggle/reset buttons mutated them while this app was backgrounded (see
/// `stopwatch_widget_callback.dart` and `StopwatchController.reloadFromDisk`).
class HomeWidgetScheduler extends ConsumerStatefulWidget {
  const HomeWidgetScheduler({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<HomeWidgetScheduler> createState() =>
      _HomeWidgetSchedulerState();
}

class _HomeWidgetSchedulerState extends ConsumerState<HomeWidgetScheduler>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_syncAll(ref.read(ntpOffsetMsProvider)));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(ref.read(stopwatchControllerProvider.notifier).reloadFromDisk());
    unawaited(ref.read(timerControllerProvider.notifier).reloadFromDisk());
  }

  @override
  Widget build(BuildContext context) {
    _listenForChanges();
    return widget.child;
  }

  void _listenForChanges() {
    ref.listen(stopwatchControllerProvider, (previous, next) {
      final value = next.value;
      if (value == null) return;
      unawaited(_syncStopwatch(value, ref.read(ntpOffsetMsProvider)));
    });
    ref.listen(nextTimeTargetProvider, (previous, next) {
      unawaited(_syncNextTarget(next, ref.read(ntpOffsetMsProvider)));
    });
    // "No next target" only means something once the list has loaded, so
    // nothing is pushed before then (see `_syncNextTarget`); push once it has.
    ref.listen(timeTargetsControllerProvider.select((a) => a.hasValue), (
      previous,
      loaded,
    ) {
      if (!loaded) return;
      unawaited(
        _syncNextTarget(
          ref.read(nextTimeTargetProvider),
          ref.read(ntpOffsetMsProvider),
        ),
      );
    });
    ref.listen(completionTimeControllerProvider, (previous, next) {
      unawaited(
        _syncCompletion(next.value?.targetTime, ref.read(ntpOffsetMsProvider)),
      );
    });
    ref.listen(timerControllerProvider, (previous, next) {
      final value = next.value;
      if (value == null) return;
      unawaited(_syncTimer(value, ref.read(ntpOffsetMsProvider)));
    });
    ref.listen(scheduleWidgetRowsProvider, (previous, next) {
      unawaited(_syncSchedule(next));
    });
    ref.listen(sessionEventControllerProvider.select((a) => a.hasValue), (
      previous,
      loaded,
    ) {
      if (!loaded) return;
      unawaited(_syncSchedule(ref.read(scheduleWidgetRowsProvider)));
    });
    // The NTP offset itself changing (a resync) means every already-synced
    // widget's Chronometer base is now stale relative to the app's
    // corrected clock, even though the underlying epoch values didn't
    // change — re-push all four rather than waiting for their own state to
    // change again.
    ref.listen(ntpOffsetMsProvider, (previous, next) {
      unawaited(_syncAll(next));
    });
  }

  Future<void> _syncAll(int ntpOffsetMs) => Future.wait([
    _syncStopwatch(ref.read(stopwatchControllerProvider).value, ntpOffsetMs),
    _syncNextTarget(ref.read(nextTimeTargetProvider), ntpOffsetMs),
    _syncCompletion(
      ref.read(completionTimeControllerProvider).value?.targetTime,
      ntpOffsetMs,
    ),
    _syncTimer(ref.read(timerControllerProvider).value, ntpOffsetMs),
    _syncSchedule(ref.read(scheduleWidgetRowsProvider)),
  ]);

  /// A sync failure (e.g. the platform channel not ready yet) is a
  /// best-effort background feature failing, not something the rest of the
  /// UI depends on — same tolerance as `NotificationScheduler`.
  Future<void> _syncStopwatch(StopwatchState? value, int ntpOffsetMs) async {
    if (value == null) return;
    try {
      await ref
          .read(homeWidgetSyncServiceProvider)
          .syncStopwatch(
            value,
            ntpOffsetMs,
          );
    } on Exception catch (e) {
      debugPrint('HomeWidgetScheduler: failed to sync stopwatch: $e');
    }
  }

  /// Not pushed while the target list is still loading (or failed to load):
  /// the widget would be blanked as if there were no target.
  Future<void> _syncNextTarget(TimeTarget? target, int ntpOffsetMs) async {
    if (!ref.read(timeTargetsControllerProvider).hasValue) return;
    try {
      await ref
          .read(homeWidgetSyncServiceProvider)
          .syncNextTarget(target, ntpOffsetMs);
    } on Exception catch (e) {
      debugPrint('HomeWidgetScheduler: failed to sync next target: $e');
    }
  }

  /// Not pushed before the completion time has loaded: a null target here
  /// means "none set" and would clear the widget.
  Future<void> _syncCompletion(DateTime? target, int ntpOffsetMs) async {
    if (!ref.read(completionTimeControllerProvider).hasValue) return;
    try {
      await ref
          .read(homeWidgetSyncServiceProvider)
          .syncCompletion(target, ntpOffsetMs);
    } on Exception catch (e) {
      debugPrint('HomeWidgetScheduler: failed to sync completion: $e');
    }
  }

  Future<void> _syncTimer(TimerState? value, int ntpOffsetMs) async {
    if (value == null) return;
    try {
      await ref
          .read(homeWidgetSyncServiceProvider)
          .syncTimer(value, ntpOffsetMs);
    } on Exception catch (e) {
      debugPrint('HomeWidgetScheduler: failed to sync timer: $e');
    }
  }

  /// Not pushed before the schedule has loaded: the widget would be emptied
  /// as if no sessions were registered.
  Future<void> _syncSchedule(List<ScheduleRow> rows) async {
    if (!ref.read(sessionEventControllerProvider).hasValue) return;
    try {
      await ref.read(homeWidgetSyncServiceProvider).syncSchedule(rows);
    } on Exception catch (e) {
      debugPrint('HomeWidgetScheduler: failed to sync schedule: $e');
    }
  }
}
