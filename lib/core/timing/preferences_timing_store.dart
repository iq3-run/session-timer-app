import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:session_timer/core/async/serial_queue.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timing_store/timing_store.dart';

const preferencesTimingStoreKey = 'timing_store_document';

const _schema = 1;
const _storeId = 'preferences';
const _maxPending = 100;

/// Stands in where there is no native store. `T` is the wall clock, and only
/// one isolate may write.
final class PreferencesTimingStore implements TimingStore {
  PreferencesTimingStore(this._nowMs);

  final int Function() _nowMs;
  final _queue = SerialQueue();

  @override
  Future<StoreSnapshot> snapshot() => _queue.run(() async {
    try {
      return StoreReady(await _read());
    } on FormatException catch (error) {
      return StoreCorrupt(error.message);
    }
  });

  @override
  Future<int?> append(TimingOperation operation) => _queue.run(() async {
    final document = await _read();
    final inbox = _as<List<Object?>>(document['inbox']);
    if (inbox.length >= _maxPending) return null;
    final seq = _as<int>(document['nextSeq']);
    inbox.add({
      'version': 1,
      'seq': seq,
      'epoch': 0,
      'kind': operation.kind,
      'target': operation.target,
      'action': operation.action,
      'args': operation.args,
      't': _nowMs(),
    });
    document['nextSeq'] = seq + 1;
    await _write(document);
    return seq;
  });

  @override
  Future<bool> commit({
    required String storeId,
    required int revision,
    required Map<String, Object?> state,
    required List<int> processed,
  }) => _queue.run(() async {
    final document = await _read();
    if (document['storeId'] != storeId || document['revision'] != revision) {
      return false;
    }
    document['state'] = state;
    _as<List<Object?>>(document['inbox']).removeWhere(
      (record) => record is Map && processed.contains(record['seq']),
    );
    await _write(document);
    return true;
  });

  @override
  Future<void> checkpoint() async {}

  @override
  Future<void> reset() => _queue.run(() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(preferencesTimingStoreKey);
  });

  Future<Map<String, Object?>> _read() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(preferencesTimingStoreKey);
    if (raw == null) return _empty();
    final decoded = _as<Map<String, Object?>>(jsonDecode(raw));
    if (decoded['schema'] != _schema) {
      throw FormatException('unknown schema: ${decoded['schema']}');
    }
    return decoded;
  }

  Future<void> _write(Map<String, Object?> document) async {
    document['revision'] = _as<int>(document['revision']) + 1;
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setString(
      preferencesTimingStoreKey,
      jsonEncode(document),
    );
    if (!saved) {
      throw PlatformException(code: 'timing_store', message: 'not saved');
    }
  }

  static Map<String, Object?> _empty() => {
    'schema': _schema,
    'storeId': _storeId,
    'revision': 0,
    'nextSeq': 1,
    'clock': {'base': 0, 'uncertainEpoch': 0},
    'state': <String, Object?>{},
    'inbox': <Object?>[],
  };

  static T _as<T>(Object? value) =>
      value is T ? value : throw FormatException('expected $T, found: $value');
}
