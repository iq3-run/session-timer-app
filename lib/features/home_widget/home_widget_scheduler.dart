import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/features/completion/completion_time_controller.dart';
import 'package:session_timer/features/home_widget/home_widget_sync_service.dart';
import 'package:session_timer/features/home_widget/next_time_target.dart';
import 'package:session_timer/features/home_widget/schedule_widget_rows.dart';
import 'package:session_timer/features/schedule/session_chain.dart';
import 'package:session_timer/features/schedule/session_event_controller.dart';
import 'package:session_timer/features/targets/time_target.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';
import 'package:session_timer/features/timing/timing_controller.dart';

/// Mounted once at the app root, alongside `NotificationScheduler`. Pushes
/// next-target, completion and schedule values to the Android home screen
/// widgets and has the stopwatch and timer ones redraw, whenever they change,
/// plus once at startup. Kept as a widget rather than a `Notifier` for the
/// same reason as `NotificationScheduler`: the sync work is async and
/// shouldn't run inside a provider's synchronous `build()`.
///
/// Also handles the reverse direction: on app resume, picks up what the
/// widgets' buttons recorded while this app was backgrounded.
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
    unawaited(_syncAll());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final timing = ref.read(timingControllerProvider.notifier);
    if (state == AppLifecycleState.paused) unawaited(timing.checkpoint());
    if (state == AppLifecycleState.resumed) unawaited(timing.refresh());
  }

  @override
  Widget build(BuildContext context) {
    _listenForChanges();
    return widget.child;
  }

  void _listenForChanges() {
    ref.listen(timingControllerProvider, (previous, next) {
      if (next.hasValue) unawaited(_redrawTiming());
    });
    ref.listen(nextTimeTargetProvider, (previous, next) {
      unawaited(_syncNextTarget(next));
    });
    // "No next target" only means something once the list has loaded, so
    // nothing is pushed before then (see `_syncNextTarget`); push once it has.
    ref.listen(timeTargetsControllerProvider.select((a) => a.hasValue), (
      previous,
      loaded,
    ) {
      if (!loaded) return;
      unawaited(_syncNextTarget(ref.read(nextTimeTargetProvider)));
    });
    ref.listen(completionTimeControllerProvider, (previous, next) {
      unawaited(_syncCompletion(next.value?.targetTime));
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
  }

  Future<void> _syncAll() => Future.wait([
    _redrawTiming(),
    _syncNextTarget(ref.read(nextTimeTargetProvider)),
    _syncCompletion(
      ref.read(completionTimeControllerProvider).value?.targetTime,
    ),
    _syncSchedule(ref.read(scheduleWidgetRowsProvider)),
  ]);

  /// A sync failure (e.g. the platform channel not ready yet) is a
  /// best-effort background feature failing, not something the rest of the
  /// UI depends on — same tolerance as `NotificationScheduler`.
  Future<void> _redrawTiming() async {
    try {
      await ref.read(homeWidgetSyncServiceProvider).redrawTimingWidgets();
    } on Exception catch (e) {
      debugPrint('HomeWidgetScheduler: failed to redraw timing widgets: $e');
    }
  }

  /// Not pushed while the target list is still loading (or failed to load):
  /// the widget would be blanked as if there were no target.
  Future<void> _syncNextTarget(TimeTarget? target) async {
    if (!ref.read(timeTargetsControllerProvider).hasValue) return;
    try {
      await ref.read(homeWidgetSyncServiceProvider).syncNextTarget(target);
    } on Exception catch (e) {
      debugPrint('HomeWidgetScheduler: failed to sync next target: $e');
    }
  }

  /// Not pushed before the completion time has loaded: a null target here
  /// means "none set" and would clear the widget.
  Future<void> _syncCompletion(DateTime? target) async {
    if (!ref.read(completionTimeControllerProvider).hasValue) return;
    try {
      await ref.read(homeWidgetSyncServiceProvider).syncCompletion(target);
    } on Exception catch (e) {
      debugPrint('HomeWidgetScheduler: failed to sync completion: $e');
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
