import 'dart:developer';

import 'package:flutter/services.dart';
import 'package:session_timer/core/timing/timing_operations.dart';
import 'package:session_timer/core/timing/timing_state.dart';
import 'package:timing_store/timing_store.dart';

sealed class TimingResult {
  const TimingResult();
}

/// Every pending operation is reflected in [state].
final class TimingApplied extends TimingResult {
  const TimingApplied(this.state, {required this.base});

  final TimingState state;

  /// `T = elapsed + base`, as of the document the state came from.
  final int base;
}

/// The stored data cannot be used, and has been left as it is.
final class TimingUnavailable extends TimingResult {
  const TimingUnavailable(this.snapshot);

  final StoreSnapshot snapshot;
}

/// Others kept writing; the operations stay recorded for the next run.
final class TimingBusy extends TimingResult {
  const TimingBusy();
}

/// Turns the recorded operations into state. Safe to run from any isolate, any
/// number of times: a commit is refused if something was written in between.
class TimingProcessor {
  const TimingProcessor(this._store);

  static const _maxAttempts = 5;

  final TimingStore _store;

  /// Records [operation], then processes whatever is pending. `accepted` is
  /// false when it was not recorded. A failure to record it is thrown; after
  /// that nothing is, so that a caller never records the same one twice.
  Future<({bool accepted, TimingResult result})> send(
    TimingOperation operation,
  ) async {
    final snapshot = await _store.snapshot();
    if (snapshot is! StoreReady) {
      return (accepted: false, result: TimingUnavailable(snapshot));
    }
    final accepted = await _store.append(operation) != null;
    if (!accepted) log('timing store is full', name: 'timing');
    return (accepted: accepted, result: await _processRecorded());
  }

  Future<TimingResult> process() async {
    for (var attempt = 0; attempt < _maxAttempts; attempt++) {
      final snapshot = await _store.snapshot();
      if (snapshot is! StoreReady) return TimingUnavailable(snapshot);
      final result = await _processOnce(snapshot.document);
      if (result != null) return result;
    }
    return const TimingBusy();
  }

  /// The state the recorded operations lead to, without saving it; null when
  /// the stored data cannot be used.
  Future<TimingApplied?> preview() async {
    final snapshot = await _store.snapshot();
    if (snapshot is! StoreReady) return null;
    try {
      final pending = _Pending.read(snapshot.document);
      return TimingApplied(pending.apply(), base: pending.base);
    } on FormatException {
      return null;
    }
  }

  Future<TimingResult> _processRecorded() async {
    try {
      return await process();
    } on PlatformException catch (error) {
      log(
        'processing failed, operations stay recorded: $error',
        name: 'timing',
      );
      return const TimingBusy();
    }
  }

  /// Null when the commit was refused and the document must be read again.
  Future<TimingResult?> _processOnce(Map<String, Object?> document) async {
    final _Pending pending;
    try {
      pending = _Pending.read(document);
    } on FormatException catch (error) {
      return TimingUnavailable(StoreCorrupt(error.message));
    }
    final state = pending.apply();
    final applied = TimingApplied(state, base: pending.base);
    if (identical(state, pending.stored)) return applied;
    final committed = await _store.commit(
      storeId: pending.storeId,
      revision: pending.revision,
      state: state.toJson(),
      processed: pending.sequences,
    );
    return committed ? applied : null;
  }
}

/// A document as read, before its operations are applied.
class _Pending {
  _Pending._(Map<String, Object?> document)
    : storeId = _as<String>(document['storeId']),
      revision = _as<int>(document['revision']),
      base = _as<int>(_as<Map<String, Object?>>(document['clock'])['base']),
      epoch = _as<int>(
        _as<Map<String, Object?>>(document['clock'])['uncertainEpoch'],
      ),
      stored = TimingState.fromJson(
        _as<Map<String, Object?>>(document['state']),
      ),
      inbox = [
        for (final record in _as<List<Object?>>(document['inbox']))
          _as<Map<String, Object?>>(record),
      ] {
    sequences = [
      for (final record in inbox) _as<int>(record['seq']),
    ];
  }

  /// Throws [FormatException] for a document of an unexpected shape.
  factory _Pending.read(Map<String, Object?> document) => _Pending._(document);

  final String storeId;
  final int revision;
  final int base;
  final int epoch;
  final TimingState stored;
  final List<Map<String, Object?>> inbox;

  late final List<int> sequences;

  /// Returns [stored] itself when there is nothing to save. Items are marked
  /// when the fold passes the reboot, so each operation lands on its own side.
  TimingState apply() {
    final applied = inbox.fold(stored, _applyOrSkip);
    final marked = _markUncertain(applied, epoch);
    // A skipped operation leaves the state alone but must still be removed.
    if (inbox.isNotEmpty && identical(marked, stored)) {
      return marked.copyWith();
    }
    return marked;
  }

  static TimingState _markUncertain(TimingState state, int epoch) {
    if (epoch <= state.seenUncertainEpoch) return state;
    return state.copyWith(
      seenUncertainEpoch: epoch,
      stopwatch: state.stopwatch.markedUncertain(),
      timers: {
        for (final MapEntry(:key, :value) in state.timers.entries)
          key: value.markedUncertain(),
      },
    );
  }

  /// One unreadable operation is dropped rather than blocking the others.
  static TimingState _applyOrSkip(
    TimingState state,
    Map<String, Object?> record,
  ) {
    try {
      final marked = _markUncertain(state, _as<int>(record['epoch']));
      return applyOperation(marked, record);
    } on FormatException catch (error) {
      log('dropped operation ${record['seq']}: $error', name: 'timing');
      return state;
    }
  }

  static T _as<T>(Object? value) =>
      value is T ? value : throw FormatException('expected $T, found: $value');
}
