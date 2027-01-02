import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/clock/load_moment.dart';
import 'package:session_timer/core/persistence/shared_preferences_provider.dart';
import 'package:session_timer/features/completion/completion_time_state.dart';

const completionTimeEpochMsKey = 'completion_time_epoch_ms';

final completionTimeControllerProvider =
    AsyncNotifierProvider<CompletionTimeController, CompletionTimeState>(
      CompletionTimeController.new,
    );

/// A stored time that has passed by the time of loading reads as unset. It
/// stays stored until the user sets or clears the time. If the clock was not
/// certain yet, the time is judged once more when it is.
class CompletionTimeController extends AsyncNotifier<CompletionTimeState> {
  /// The stored time, when it was judged by a clock that was not certain and
  /// the user has not replaced it since.
  ({int epochMs, LoadMoment moment})? _unsure;

  /// The stored time, where it is not certain that it has passed (or not).
  DateTime? get unsureTime => switch (_unsure) {
    (:final epochMs, moment: _) => DateTime.fromMillisecondsSinceEpoch(epochMs),
    null => null,
  };

  @override
  Future<CompletionTimeState> build() async {
    ref.listen(clockIsCertainProvider, (_, certain) {
      if (certain) unawaited(_judgeAgain());
    });
    final prefs = await ref.watch(sharedPreferencesProvider.future);
    // A setTarget/clear call may have already landed on `state` while this
    // build() was awaiting the prefs future above — don't clobber it with a
    // stale read.
    if (state.hasValue) return state.value!;

    final storedEpochMs = prefs.getInt(completionTimeEpochMsKey);
    if (storedEpochMs == null) return const CompletionTimeState();

    final moment = await ref.read(loadMomentProvider)();
    // The same again, for this wait.
    if (state.hasValue) return state.value!;
    if (!moment.wasCertain) _unsure = (epochMs: storedEpochMs, moment: moment);
    return _judged(storedEpochMs, moment);
  }

  CompletionTimeState _judged(int epochMs, LoadMoment moment) =>
      epochMs > moment.time.millisecondsSinceEpoch
      ? CompletionTimeState(targetEpochMs: epochMs)
      : const CompletionTimeState();

  Future<void> _judgeAgain() async {
    try {
      // [build] may not have published its value yet.
      await future;
    } on Object {
      // A failed write, already reported, or nothing loaded to judge.
    }
    final unsure = _unsure;
    if (unsure == null || !ref.mounted) return;
    _unsure = null;
    final judged = _judged(unsure.epochMs, unsure.moment);
    if (judged.targetEpochMs == state.value?.targetEpochMs) return;
    state = AsyncData(judged);
  }

  Future<void> setTarget(DateTime target) async {
    final prefs = await ref.read(sharedPreferencesProvider.future);
    final epochMs = target.millisecondsSinceEpoch;
    try {
      final persisted = await prefs.setInt(completionTimeEpochMsKey, epochMs);
      if (persisted) _unsure = null;
      state = persisted
          ? AsyncData(CompletionTimeState(targetEpochMs: epochMs))
          : _persistenceFailure('persist');
    } on Exception catch (e, st) {
      state = AsyncError(e, st);
    }
  }

  Future<void> clear() async {
    final prefs = await ref.read(sharedPreferencesProvider.future);
    try {
      final cleared = await prefs.remove(completionTimeEpochMsKey);
      if (cleared) _unsure = null;
      state = cleared
          ? const AsyncData(CompletionTimeState())
          : _persistenceFailure('clear');
    } on Exception catch (e, st) {
      state = AsyncError(e, st);
    }
  }

  AsyncValue<CompletionTimeState> _persistenceFailure(String action) {
    return AsyncError(
      Exception(
        'SharedPreferences reported failure to $action completion time '
        '($completionTimeEpochMsKey)',
      ),
      StackTrace.current,
    );
  }
}
