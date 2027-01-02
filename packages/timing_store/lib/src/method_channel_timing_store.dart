import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:timing_store/src/timing_store_api.dart';

/// The Android implementation. Failures surface as [PlatformException].
final class MethodChannelTimingStore implements TimingStore {
  const MethodChannelTimingStore();

  static const channel = MethodChannel('timing_store');

  @override
  Future<StoreSnapshot> snapshot() async {
    final reply = (await channel.invokeMapMethod<String, Object?>('snapshot'))!;
    return switch (reply['status']) {
      'ready' => StoreReady(
        jsonDecode(reply['document']! as String) as Map<String, Object?>,
      ),
      'newerSchema' => StoreNewerSchema(reply['schema']! as int),
      'corrupt' => StoreCorrupt('${reply['reason']}'),
      final status => throw StateError('unknown snapshot status: $status'),
    };
  }

  @override
  Future<int?> append(TimingOperation operation) =>
      channel.invokeMethod<int>('append', {
        'kind': operation.kind,
        'target': operation.target,
        'action': operation.action,
        'args': jsonEncode(operation.args),
      });

  @override
  Future<bool> commit({
    required String storeId,
    required int revision,
    required Map<String, Object?> state,
    required List<int> processed,
  }) async => (await channel.invokeMethod<bool>('commit', {
    'storeId': storeId,
    'revision': revision,
    'state': jsonEncode(state),
    'processed': processed,
  }))!;

  @override
  Future<void> checkpoint() => channel.invokeMethod<void>('checkpoint');

  @override
  Future<void> reset() => channel.invokeMethod<void>('reset');
}

/// The Android implementation. Failures surface as [PlatformException].
final class MethodChannelClockReferenceStore implements ClockReferenceStore {
  const MethodChannelClockReferenceStore();

  static const MethodChannel _channel = MethodChannelTimingStore.channel;

  @override
  Future<int?> bootCount() => _channel.invokeMethod<int>('bootCount');

  @override
  Future<String?> read() => _channel.invokeMethod<String>('readClockReference');

  @override
  Future<void> write(String text) =>
      _channel.invokeMethod<void>('writeClockReference', {'text': text});
}
