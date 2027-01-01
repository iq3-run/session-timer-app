import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:timing_store/timing_store.dart';

/// Behaves like the native store, with `t` set by the test.
class FakeTimingStore implements TimingStore {
  int t = 0;
  int uncertainEpoch = 0;
  int revision = 0;
  int commits = 0;

  /// Runs before a commit, to stand in for another writer.
  Future<void> Function()? beforeCommit;
  StoreSnapshot? unavailable;

  /// Makes reading fail, as a passing I/O error would.
  bool unreadable = false;
  Map<String, Object?> state = {};
  final inbox = <Map<String, Object?>>[];
  bool full = false;
  var _nextSeq = 1;

  @override
  Future<StoreSnapshot> snapshot() async =>
      (unreadable ? throw PlatformException(code: 'timing_store') : null) ??
      unavailable ??
      StoreReady(
        _copy({
          'storeId': 'fake',
          'revision': revision,
          'clock': {'base': 0, 'uncertainEpoch': uncertainEpoch},
          'state': state,
          'inbox': inbox,
        }),
      );

  @override
  Future<int?> append(TimingOperation operation) async {
    if (unavailable != null) throw StateError('unavailable');
    if (full) return null;
    final seq = _nextSeq++;
    inbox.add(
      _copy({
        'version': 1,
        'seq': seq,
        'epoch': uncertainEpoch,
        'kind': operation.kind,
        'target': operation.target,
        'action': operation.action,
        'args': operation.args,
        't': t,
      }),
    );
    revision++;
    return seq;
  }

  @override
  Future<bool> commit({
    required String storeId,
    required int revision,
    required Map<String, Object?> state,
    required List<int> processed,
  }) async {
    await beforeCommit?.call();
    if (revision != this.revision) return false;
    this.state = _copy(state);
    inbox.removeWhere((record) => processed.contains(record['seq']));
    this.revision++;
    commits++;
    return true;
  }

  @override
  Future<void> checkpoint() async {}

  @override
  Future<void> reset() async {}

  Map<String, Object?> _copy(Map<String, Object?> json) =>
      jsonDecode(jsonEncode(json)) as Map<String, Object?>;
}
