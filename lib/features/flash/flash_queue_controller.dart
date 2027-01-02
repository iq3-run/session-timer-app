import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/core/lifecycle/app_foreground.dart';
import 'package:session_timer/core/timing/timing_state.dart';
import 'package:session_timer/features/completion/completion_time_controller.dart';
import 'package:session_timer/features/completion/completion_time_state.dart';
import 'package:session_timer/features/flash/flash_event.dart';
import 'package:session_timer/features/flash/flash_points_controller.dart';
import 'package:session_timer/features/notifications/notification_service.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';
import 'package:session_timer/features/timing/timing_controller.dart';

/// How close two flash instants have to be to fold into a single played
/// flash rather than queueing separately (spec 3-5-1節).
const _flashMergeThreshold = Duration(seconds: 1);

class FlashQueueState {
  const FlashQueueState({required this.firedIds, this.active});

  /// The event currently animating in `FlashOverlay`, if any.
  final FlashEvent? active;

  /// Ids of every event whose window has been entered (played, merged into
  /// another flash, or missed while backgrounded) — used by
  /// `FlashPointsChipRow` to render "済" instead of a countdown.
  final Set<String> firedIds;
}

final flashQueueControllerProvider =
    NotifierProvider<FlashQueueController, FlashQueueState>(
      FlashQueueController.new,
    );

class FlashQueueController extends Notifier<FlashQueueState> {
  final Set<String> _firedIds = {};

  /// Flashes waiting to play. Each is never empty: the event that plays, then
  /// the ones folded into it, which take its place if it is dropped.
  List<List<FlashEvent>> _queue = [];

  /// The playing flash, in the same form. Empty while nothing plays.
  List<FlashEvent> _active = [];
  CompletionTimeState? _lastCompletion;
  TimingState _lastTiming = const TimingState();

  @override
  FlashQueueState build() {
    final tick = ref.watch(nowProvider);
    // Right after a sync the last tick is still of the old correction. What is
    // judged by it, e.g. a completion time that is back, could count as missed.
    final now = tick.isLoading
        ? ref.read(correctedNowProvider)()
        : tick.value ?? ref.read(correctedNowProvider)();
    final completionAsync = ref.watch(completionTimeControllerProvider);
    final targetsAsync = ref.watch(timeTargetsControllerProvider);
    final timingAsync = ref.watch(timingControllerProvider);
    final flashPointsAsync = ref.watch(flashPointsControllerProvider);
    final completion = completionAsync.value;
    final targets = targetsAsync.value ?? const [];
    final timing = timingAsync.value;
    final flashPoints = flashPointsAsync.value ?? const [];
    final flashEnabledMinutes = [
      for (final p in flashPoints)
        if (p.flashEnabled) p.minutes,
    ];

    _purgeFiredIdsForSourceChanges(
      completion,
      timing?.state ?? const TimingState(),
    );

    // Sorted chronologically so that when several windows open in the same
    // build (e.g. resuming from a long background gap), each new event is
    // compared against its true nearest neighbor for merging — not just
    // whichever source happened to list it first.
    final candidates = [
      ...completionFlashEvents(completion, flashEnabledMinutes),
      ...targetFlashEvents(targets),
      ...allTimerFlashEvents(timing, ref.read(correctedNowProvider)()),
    ]..sort((a, b) => a.instant.compareTo(b.instant));

    // Only trust `candidates` as the full picture when every source
    // has a value this build — one still loading, or whose first load
    // failed, reads as an empty/null value, which would otherwise look
    // identical to "this source's events are genuinely gone" and wipe
    // unrelated already-queued events. (A source whose later save failed
    // keeps its last good value, so it still counts as having one.)
    final sourcesHealthy =
        completionAsync.hasValue &&
        targetsAsync.hasValue &&
        // Unreadable data has no timer events, and stays unreadable.
        (timingAsync.hasValue || timingAsync.hasError) &&
        flashPointsAsync.hasValue;
    if (sourcesHealthy) _purgeQueuedEventsNoLongerCandidates(candidates);
    _refreshQueuedEvents(candidates);

    for (final event in candidates) {
      _admit(event, now);
    }
    _promoteNextIfIdle();

    return _snapshot();
  }

  FlashQueueState _snapshot() => FlashQueueState(
    active: _active.firstOrNull,
    firedIds: {..._firedIds},
  );

  /// A source's state object is replaced on every setTarget()/clear() call
  /// (Riverpod notifiers always construct a fresh instance), even when the
  /// resulting epoch happens to equal the previous one — e.g. clearing the
  /// completion time and re-picking the exact same clock time. Ids embed
  /// only the epoch, so without this, re-picking an identical epoch would
  /// collide with already-fired ids from the prior schedule and never flash
  /// again. Purging on every such change (not just epoch changes) catches
  /// that case too.
  void _purgeFiredIdsForSourceChanges(
    CompletionTimeState? completion,
    TimingState timing,
  ) {
    _purgeStaleFiredIds('completion:', completion, _lastCompletion);
    _lastCompletion = completion;
    for (var number = 1; number <= maxTimers; number++) {
      final deadlineT = timing.timer(number).deadlineT;
      if (deadlineT == _lastTiming.timer(number).deadlineT) continue;
      _firedIds.removeWhere(
        (id) => id.startsWith('${timerEventIdPrefix(number)}:'),
      );
    }
    _lastTiming = timing;
  }

  /// Drops every fired id under [prefix] when [current] is a different
  /// object than [previous] — i.e. the source was just set or cleared,
  /// regardless of whether the resulting value happens to read the same.
  void _purgeStaleFiredIds(String prefix, Object? current, Object? previous) {
    if (identical(current, previous)) return;
    _firedIds.removeWhere((id) => id.startsWith(prefix));
  }

  /// Drops queued (not yet playing) events whose id no longer appears among
  /// [candidates] — e.g. a flash point disabled while its event was still
  /// waiting in `_queue`. Deliberately leaves the playing event alone:
  /// interrupting an animation already in progress needs `FlashOverlay`'s
  /// completion callback to validate the event id before calling `advance()`,
  /// which is a UX decision (cut the flash short vs. let it finish) left for a
  /// separate change.
  void _purgeQueuedEventsNoLongerCandidates(List<FlashEvent> candidates) {
    final candidateIds = candidates.map((e) => e.id).toSet();
    _keepQueued((e) => candidateIds.contains(e.id));
    _active = [
      ..._active.take(1),
      ..._active.skip(1).where((e) => candidateIds.contains(e.id)),
    ];
  }

  void _keepQueued(bool Function(FlashEvent event) test) {
    _queue = [
      for (final flash in _queue)
        if (flash.where(test).toList() case final kept when kept.isNotEmpty)
          kept,
    ];
  }

  /// A new NTP offset moves a timer's instants without changing their ids, so
  /// what is still waiting takes the latest one.
  void _refreshQueuedEvents(List<FlashEvent> candidates) {
    final latest = {for (final event in candidates) event.id: event};
    _queue = [
      for (final flash in _queue)
        [for (final event in flash) latest[event.id] ?? event],
    ]..sort((a, b) => a.first.instant.compareTo(b.first.instant));
    _active = [
      ..._active.take(1),
      for (final event in _active.skip(1)) latest[event.id] ?? event,
    ];
  }

  void _promoteNextIfIdle() {
    if (_active.isEmpty && _queue.isNotEmpty) {
      _active = _queue.removeAt(0);
    }
  }

  /// Called by `FlashOverlay` when its animation for the current `active`
  /// event finishes — advances to the next queued event, chaining queued
  /// flashes back-to-back without a gap (spec 3-5-1節: 再生中の演出を中断
  /// せずキューイングして順番に再生する).
  void advance() {
    _active = [];
    _promoteNextIfIdle();
    state = _snapshot();
  }

  /// Drops every flash — playing or queued — whose instant has already
  /// passed. Called when the app returns to the foreground.
  ///
  /// While the app was in the background the clock kept admitting events,
  /// but no frames were drawn, so the playing flash's animation had not
  /// advanced: it would start its full 3s only once frames resume, long
  /// after the moment it was for (the notification for it has already been
  /// delivered). Flashes whose moment is still ahead are left to play.
  ///
  /// [now] is for tests; by default it is the device clock plus the NTP
  /// offset, like the rest of the flash logic.
  void dropElapsed({DateTime? now}) {
    now ??= ref.read(correctedNowProvider)();
    final cutoff = now;
    _keepQueued((event) => event.instant.isAfter(cutoff));
    final active = _active.firstOrNull;
    if (active != null && !active.instant.isAfter(cutoff)) {
      // One folded into it may still be ahead, and plays in its place.
      _active = _active.where((e) => e.instant.isAfter(cutoff)).toList();
      _promoteNextIfIdle();
    }
    state = _snapshot();
  }

  void _admit(FlashEvent event, DateTime now) {
    if (_firedIds.contains(event.id)) return;

    if (now.isBefore(event.windowStart)) return; // not due yet

    // Window already closed — either fired earlier this session (handled
    // above) or missed entirely (e.g. backgrounded through it). Either way
    // it's done; mark it so a burst of past events never replays.
    _firedIds.add(event.id);
    if (now.isAfter(event.instant)) return;

    // The flash is about to play (alone or merged into another), so the
    // device notification for this instant would only duplicate it (#95).
    // Started here rather than when the animation begins: the notification
    // is due at `instant`, this is at most `flashAnimationDuration` before.
    //
    // Only while the app is in the foreground: the clock keeps ticking for a
    // while after the app is backgrounded or the screen turns off, so a
    // window can open here with nobody watching the flash — and the
    // notification is then the only signal the user gets.
    if (ref.read(appInForegroundProvider)()) _cancelNotification(event);

    _enqueue(event);
  }

  void _cancelNotification(FlashEvent event) {
    unawaited(
      ref
          .read(notificationServiceProvider)
          .cancelForEvent(event)
          .onError<Object>(
            (e, _) => debugPrint(
              'FlashQueueController: failed to cancel notification: $e',
            ),
          ),
    );
  }

  /// Queues [event], unless it lands within [_flashMergeThreshold] of the last
  /// queued flash or, with none queued, the playing one — then it's folded
  /// into that flash instead of getting its own (spec 3-5-1節).
  void _enqueue(FlashEvent event) {
    final nearest = _queue.lastOrNull ?? _active;
    if (nearest.isNotEmpty && _isMergeable(event, nearest.first)) {
      nearest.add(event);
    } else {
      _queue.add([event]);
    }
  }

  bool _isMergeable(FlashEvent event, FlashEvent into) =>
      event.instant.difference(into.instant).abs() <= _flashMergeThreshold;
}
