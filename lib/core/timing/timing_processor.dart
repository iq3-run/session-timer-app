import 'dart:developer';

import 'package:session_timer/core/timing/timing_operations.dart';
import 'package:session_timer/core/timing/timing_state.dart';
import 'package:timing_store/timing_store.dart';

sealed class TimingResult {
  const TimingResult();
}

/// Every pending operation is reflected in [state].
final class TimingApplied extends TimingResult {
  const TimingApplied(this.state);

  final TimingState state;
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
  /// false when too many operations were already waiting.
  Future<({bool accepted, TimingResult result})> send(
    TimingOperation operation,
  ) async {
    final accepted = await _store.append(operation) != null;
    if (!accepted) log('timing store is full', name: 'timing');
    return (accepted: accepted, result: await process());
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

  /// Null when the commit was refused and the document must be read again.
  Future<TimingResult?> _processOnce(Map<String, Object?> document) async {
    final TimingState stored;
    final List<Map<String, Object?>> inbox;
    final int epoch;
    try {
      stored = TimingState.fromJson(document['state']! as Map<String, Object?>);
      inbox = (document['inbox']! as List).cast<Map<String, Object?>>();
      final clock = document['clock']! as Map<String, Object?>;
      epoch = (clock['uncertainEpoch']! as num).toInt();
    } on FormatException catch (error) {
      return TimingUnavailable(StoreCorrupt(error.message));
    }
    final marked = _markUncertain(stored, epoch);
    if (inbox.isEmpty && identical(marked, stored)) {
      return TimingApplied(stored);
    }
    final state = inbox.fold(marked, _applyOrSkip);
    final committed = await _store.commit(
      storeId: document['storeId']! as String,
      revision: (document['revision']! as num).toInt(),
      state: state.toJson(),
      processed: [for (final record in inbox) (record['seq']! as num).toInt()],
    );
    return committed ? TimingApplied(state) : null;
  }

  /// Done before applying, so that items started after the reboot are not
  /// marked.
  TimingState _markUncertain(TimingState state, int epoch) {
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
  TimingState _applyOrSkip(TimingState state, Map<String, Object?> record) {
    try {
      return applyOperation(state, record);
    } on FormatException catch (error) {
      log('dropped operation ${record['seq']}: $error', name: 'timing');
      return state;
    }
  }
}
