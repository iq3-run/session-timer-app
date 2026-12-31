import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('timing_store');

/// Linux `CLOCK_BOOTTIME`: monotonic and counting while the device sleeps.
const _clockBoottime = 7;

final class _Timespec extends Struct {
  @Long()
  external int seconds;

  @Long()
  external int nanoseconds;
}

typedef _ClockNative = Int32 Function(Int32, Pointer<_Timespec>);
typedef _ClockDart = int Function(int, Pointer<_Timespec>);

final _ClockDart _clockGettime = DynamicLibrary.process()
    .lookupFunction<_ClockNative, _ClockDart>('clock_gettime');

int boottimeMillis() {
  final spec = calloc<_Timespec>();
  try {
    if (_clockGettime(_clockBoottime, spec) != 0) {
      throw StateError('clock_gettime failed');
    }
    return spec.ref.seconds * 1000 + spec.ref.nanoseconds ~/ 1000000;
  } finally {
    calloc.free(spec);
  }
}

Future<Map<String, int>> nativeClock() async =>
    (await _channel.invokeMapMethod<String, int>('clock'))!;

Future<Map<String, Object?>> readStore() async =>
    jsonDecode((await _channel.invokeMethod<String>('read'))!)
        as Map<String, Object?>;

Future<int> appendOperation(String source) async =>
    (await _channel.invokeMethod<int>('append', {'source': source}))!;

Future<bool> commitStore(int revision, Map<String, Object?> doc) async =>
    (await _channel.invokeMethod<bool>('commit', {
      'revision': revision,
      'doc': jsonEncode(doc),
    }))!;

/// Applies every pending operation once, retrying if someone else wrote first.
/// Returns how many were applied.
Future<int> processInbox(String processor, {bool failBeforeCommit = false}) async {
  for (var attempt = 0; attempt < 5; attempt++) {
    final doc = await readStore();
    final inbox = (doc['inbox']! as List).cast<Map<String, Object?>>();
    if (inbox.isEmpty) return 0;
    final now = boottimeMillis();
    for (final op in inbox) {
      (doc['applied']! as List).add({
        'seq': op['seq'],
        'source': op['source'],
        'by': processor,
        'delayMs': now - (op['elapsed']! as int),
      });
    }
    doc['inbox'] = <Object?>[];
    if (failBeforeCommit) throw StateError('F0: induced failure before commit');
    if (await commitStore(doc['revision']! as int, doc)) return inbox.length;
  }
  throw StateError('F0: commit lost five times in a row');
}
