import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/async/serial_queue.dart';
import 'package:session_timer/core/timing/timing_operations.dart';
import 'package:session_timer/core/timing/timing_platform.dart';
import 'package:session_timer/core/timing/timing_processor.dart';
import 'package:session_timer/core/timing/timing_state.dart';
import 'package:session_timer/features/timer/timer_state.dart';
import 'package:session_timer/features/timing/timing_view.dart';
import 'package:timing_store/timing_store.dart';

/// The stored data cannot be used; [snapshot] says why.
class TimingUnavailableException implements Exception {
  const TimingUnavailableException(this.snapshot);

  final StoreSnapshot snapshot;

  @override
  String toString() => 'timing store is unavailable: $snapshot';
}

/// Not retried: unreadable data stays so until the user acts, and whoever
/// waits for the first load has to be told that it failed.
final timingControllerProvider =
    AsyncNotifierProvider<TimingController, TimingView>(
      TimingController.new,
      retry: (_, _) => null,
    );

/// A smaller move of the wall clock against `T` is not worth redoing anything.
const _clockChangeThresholdMs = 1000;

const _retryDelay = Duration(seconds: 1);
const _maxRetries = 5;

/// The stopwatch and the timer, as one stored value.
class TimingController extends AsyncNotifier<TimingView> {
  final _queue = SerialQueue();
  int? _wallMinusT;
  int _clockChanges = 0;

  /// An operation was recorded but is not in the state yet.
  bool _unapplied = false;
  Timer? _retry;

  TimingPlatform get _platform => ref.read(timingPlatformProvider);

  TimingProcessor get _processor => TimingProcessor(_platform.store);

  @override
  Future<TimingView> build() {
    ref.onDispose(() => _retry?.cancel());
    return _queue.run(() async => _view(await _processor.process()));
  }

  Future<void> toggleStopwatch() => _run(() async {
    // Start and pause cannot be told apart without what has been recorded, so
    // if that cannot be read this throws and records nothing.
    if (_unapplied) await _showRecorded();
    final running = state.value?.state.stopwatch.isRunning ?? false;
    await _send(
      stopwatchOperation(
        running ? StopwatchAction.pause : StopwatchAction.start,
      ),
    );
  });

  /// Also resets every timer.
  Future<void> resetStopwatch() =>
      _run(() => _send(stopwatchOperation(StopwatchAction.reset)));

  /// Reset and start again; resets the timers that have run out.
  Future<void> restartStopwatch() =>
      _run(() => _send(stopwatchOperation(StopwatchAction.restart)));

  /// Starts timing a lap from here, or starts it over.
  Future<void> lapStopwatch() =>
      _run(() => _send(stopwatchOperation(StopwatchAction.lap)));

  Future<void> setElapsed(Duration elapsed) => _run(
    () => _send(
      stopwatchOperation(StopwatchAction.setElapsed, value: elapsed),
    ),
  );

  Future<void> startTimer(int number, TimerMode mode, Duration duration) =>
      _run(
        () => _send(
          timerOperation(
            TimerAction.start,
            number: number,
            mode: mode,
            duration: duration,
          ),
        ),
      );

  Future<void> addTime(int number, Duration amount) => _run(
    () => _send(
      timerOperation(TimerAction.addTime, number: number, duration: amount),
    ),
  );

  Future<void> quickStart(int number, Duration amount) => _run(
    () => _send(
      timerOperation(TimerAction.quickStart, number: number, duration: amount),
    ),
  );

  Future<void> resetTimer(int number) =>
      _run(() => _send(timerOperation(TimerAction.reset, number: number)));

  /// Picks up what a widget recorded while this isolate was not looking.
  Future<void> refresh() => _run(() async {
    _publish(await _processor.process());
  });

  /// Remembers "now" for the next reboot to measure from. A failure is only
  /// logged: it says nothing about the value being shown.
  Future<void> checkpoint() => _queue.run(() async {
    try {
      await _platform.store.checkpoint();
    } on Object catch (error) {
      debugPrint('TimingController: checkpoint failed: $error');
    }
  });

  /// Discards data that cannot be read. Only on the user's request.
  Future<void> startOver() => _run(() async {
    await _platform.store.reset();
    _publish(await _processor.process());
  });

  /// Runs [task] after the first load and any task already queued. A failure
  /// becomes the state, which keeps the last value.
  Future<void> _run(Future<void> Function() task) async {
    try {
      await future;
    } on Object catch (error) {
      debugPrint('TimingController: not loaded: $error');
    }
    return _queue.run(() async {
      if (!ref.mounted) return;
      try {
        // So that what it recorded is saved before anything follows.
        if (_unapplied) await _applyRecorded();
        await task();
      } on Object catch (error, stack) {
        debugPrint('TimingController: $error');
        if (ref.mounted) state = AsyncError(error, stack);
      }
    });
  }

  Future<void> _send(TimingOperation operation) async {
    final sent = await _processor.send(operation);
    // Recorded but not applied yet: the next run applies it, and asking the
    // user to try again would apply it twice.
    if (sent.accepted && sent.result is TimingBusy) {
      _unapplied = true;
      try {
        await _showRecorded();
      } on Object catch (error) {
        debugPrint('TimingController: cannot preview: $error');
      }
      _retryLater(_maxRetries);
      return;
    }
    _publish(sent.result);
    if (!sent.accepted && sent.result is TimingApplied) {
      throw StateError('too many pending operations');
    }
  }

  /// Shows what was recorded although it is not saved yet, so that the next
  /// press is decided by what is on the screen.
  Future<void> _showRecorded() async {
    final recorded = await _processor.preview();
    if (recorded == null) throw StateError('cannot read what was recorded');
    if (ref.mounted) state = AsyncData(_view(recorded));
  }

  /// Quiet on failure: the operation is recorded, so there is nothing for the
  /// user to redo.
  Future<void> _applyRecorded() async {
    try {
      final result = await _processor.process();
      if (result is TimingApplied) _publish(result);
    } on Object catch (error) {
      debugPrint('TimingController: not applied yet: $error');
    }
  }

  void _retryLater(int attempts) {
    _retry?.cancel();
    if (attempts == 0 || !ref.mounted) return;
    _retry = Timer(_retryDelay, () {
      unawaited(
        _queue.run(() async {
          if (!ref.mounted || !_unapplied) return;
          await _applyRecorded();
          if (_unapplied) _retryLater(attempts - 1);
        }),
      );
    });
  }

  void _publish(TimingResult result) {
    if (!ref.mounted) return;
    state = AsyncData(_view(result));
    _unapplied = false;
  }

  TimingView _view(TimingResult result) => switch (result) {
    TimingApplied(:final state, :final base) => _applied(state, base),
    TimingUnavailable(:final snapshot) => throw TimingUnavailableException(
      snapshot,
    ),
    TimingBusy() => throw StateError('the timing store is busy'),
  };

  TimingView _applied(TimingState state, int base) {
    final elapsedMs = _platform.elapsedMs;
    final wallMinusT =
        DateTime.now().millisecondsSinceEpoch - elapsedMs() - base;
    final previous = _wallMinusT;
    if (previous == null ||
        (wallMinusT - previous).abs() > _clockChangeThresholdMs) {
      if (previous != null) _clockChanges++;
      _wallMinusT = wallMinusT;
    }
    return TimingView(
      state: state,
      base: base,
      elapsedMs: elapsedMs,
      clockChanges: _clockChanges,
    );
  }
}
