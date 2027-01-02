import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timing_store/timing_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const store = MethodChannelTimingStore();
  final calls = <MethodCall>[];
  Object? reply;

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(MethodChannelTimingStore.channel, (
          call,
        ) async {
          calls.add(call);
          return reply;
        });
  });

  test('decodes each kind of snapshot', () async {
    reply = {'status': 'ready', 'document': '{"revision":3}'};
    final ready = await store.snapshot() as StoreReady;
    expect(ready.document['revision'], 3);

    reply = {'status': 'newerSchema', 'schema': 2};
    expect((await store.snapshot() as StoreNewerSchema).schema, 2);

    reply = {'status': 'corrupt', 'reason': 'bad'};
    expect((await store.snapshot() as StoreCorrupt).reason, 'bad');
  });

  test('sends an operation with its arguments as JSON', () async {
    reply = 4;

    final seq = await store.append(
      const TimingOperation(
        kind: 'timer',
        target: 'timer-1',
        action: 'add',
        args: {'seconds': 30},
      ),
    );

    expect(seq, 4);
    final arguments = calls.single.arguments as Map<Object?, Object?>;
    expect(jsonDecode(arguments['args']! as String), {'seconds': 30});
  });

  test('commits the state with what was processed', () async {
    reply = false;

    final committed = await store.commit(
      storeId: 'a',
      revision: 1,
      state: {'x': 1},
      processed: [1, 2],
    );

    expect(committed, isFalse);
    final arguments = calls.single.arguments as Map<Object?, Object?>;
    expect(arguments['processed'], [1, 2]);
    expect(arguments['state'], '{"x":1}');
  });

  test('reads and writes the clock reference', () async {
    const reference = MethodChannelClockReferenceStore();
    reply = 7;
    expect(await reference.bootCount(), 7);
    reply = null;
    expect(await reference.bootCount(), isNull);
    expect(await reference.read(), isNull);
    await reference.write('text');

    expect(calls.map((call) => call.method), [
      'bootCount',
      'bootCount',
      'readClockReference',
      'writeClockReference',
    ]);
    expect(calls.last.arguments, {'text': 'text'});
  });
}
