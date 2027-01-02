import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/features/home_widget/home_widget_gateway.dart';
import 'package:session_timer/features/schedule/session_chain.dart';
import 'package:session_timer/features/schedule/session_schedule_formatting.dart';
import 'package:session_timer/features/targets/time_target.dart';

const stopwatchWidgetAndroidName = 'StopwatchWidgetProvider';

const nextTargetEpochMsKey = 'next_target_epoch_ms';
const nextTargetWidgetAndroidName = 'NextTargetWidgetProvider';

const completionTargetEpochMsKey = 'completion_target_epoch_ms';
const completionWidgetAndroidName = 'CompletionCountdownWidgetProvider';

const timerWidgetAndroidName = 'TimerWidgetProvider';
const timerControlWidgetAndroidName = 'TimerControlWidgetProvider';

const scheduleEventsJsonKey = 'schedule_events_json';
const scheduleWidgetAndroidName = 'ScheduleWidgetProvider';

/// Pushes app state to the Android home screen widgets' own data store
/// (a `SharedPreferences` file separate from the app's own, owned by the
/// `home_widget` plugin) and asks each widget's `AppWidgetProvider` to
/// redraw. Each widget then free-runs its own `Chronometer` view natively —
/// this is only called when the underlying state actually changes, not on
/// every clock tick.
///
/// Every numeric value is sent through `saveWidgetData` as a [String], never
/// a Dart `int` directly. The plugin's method channel encodes a Dart `int`
/// as a platform Int32 or Int64 depending on its *magnitude* (Flutter's
/// standard codec, not a fixed Dart type), and the Android side stores
/// whichever it receives via `SharedPreferences.putInt`/`putLong`. A small
/// `accumulatedMs` (e.g. `0` right after a reset) round-trips as Int32, but
/// the same key later holds a multi-hour value that round-trips as Int64 —
/// so a native reader fixed on `getLong` would throw `ClassCastException`
/// against an entry that was actually stored as `Int`. Sending a String and
/// parsing it natively with `toLongOrNull()` sidesteps this entirely. `null`
/// is still passed through as-is (not the string `"null"`) so the plugin's
/// own null handling removes the key, matching "unset" on the native side.
class HomeWidgetSyncService {
  HomeWidgetSyncService(this._gateway);

  final HomeWidgetGateway _gateway;

  /// The stopwatch and timer widgets read the timing store themselves, so
  /// there is nothing to hand over: only to tell them to redraw.
  Future<void> redrawTimingWidgets() async {
    await _gateway.updateWidget(androidName: stopwatchWidgetAndroidName);
    await _gateway.updateWidget(androidName: timerWidgetAndroidName);
    await _gateway.updateWidget(androidName: timerControlWidgetAndroidName);
  }

  /// The next-target and completion widgets count down by the device clock,
  /// like the clock widget beside them. They are redrawn while the app is not
  /// running, when a correction handed over earlier may no longer be right.
  Future<void> syncNextTarget(TimeTarget? target) async {
    await _gateway.saveWidgetData(
      nextTargetEpochMsKey,
      target?.epochMs.toString(),
    );
    await _gateway.updateWidget(androidName: nextTargetWidgetAndroidName);
  }

  Future<void> syncCompletion(DateTime? target) async {
    await _gateway.saveWidgetData(
      completionTargetEpochMsKey,
      target?.millisecondsSinceEpoch.toString(),
    );
    await _gateway.updateWidget(androidName: completionWidgetAndroidName);
  }

  /// Unlike the other syncs, this one carries fully-formatted display
  /// strings rather than raw epoch values — the widget has no `Chronometer`
  /// to drive natively, so there's nothing for the native side to compute
  /// from a number, and reusing `formatScheduleDate`/`formatGap` here avoids
  /// reimplementing their weekday-label lookup and gap-string format in
  /// Kotlin. `chainGap`/`todayGap` are sent as `''` (not omitted) when a row
  /// has none — same "always blank, not absent" contract the read-only
  /// schedule table's own `DataCell`s use — so the native side can treat a
  /// missing/malformed key the same as any other JSON parse failure.
  Future<void> syncSchedule(List<ScheduleRow> rows) async {
    final json = jsonEncode([
      for (final row in rows)
        {
          'label': row.label,
          'date': formatScheduleDate(row.date),
          'isToday': row.isToday,
          'chainGap': formatChainGap(row),
          'todayGap': formatGap(row.todayGap),
        },
    ]);
    await _gateway.saveWidgetData(scheduleEventsJsonKey, json);
    await _gateway.updateWidget(androidName: scheduleWidgetAndroidName);
  }
}

final homeWidgetSyncServiceProvider = Provider<HomeWidgetSyncService>(
  (ref) => HomeWidgetSyncService(ref.watch(homeWidgetGatewayProvider)),
);
