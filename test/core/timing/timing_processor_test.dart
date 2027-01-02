import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/core/timing/timing_operations.dart';
import 'package:session_timer/core/timing/timing_processor.dart';
import 'package:session_timer/core/timing/timing_state.dart';
import 'package:session_timer/features/timer/timer_state.dart';
import 'package:timing_store/timing_store.dart';

import 'fake_timing_store.dart';

const _halfMinute = Duration(seconds: 30);
const _fiveMinutes = Duration(minutes: 5);

void main() {
  late FakeTimingStore store;
  late TimingProcessor processor;

  setUp(() {
    store = FakeTimingStore();
    processor = TimingProcessor(store);
  });

  Future<TimingState> process() async =>
      (await processor.process() as TimingApplied).state;

  Future<void> record(int t, TimingOperation operation) async {
    store.t = t;
    await store.append(operation);
  }

  TimingOperation add30() =>
      timerOperation(TimerAction.addTime, duration: _halfMinute);

  TimingOperation start(TimerMode mode, {int number = 1}) => timerOperation(
    TimerAction.start,
    number: number,
    mode: mode,
    duration: _fiveMinutes,
  );

  group('+30 seconds', () {
    test('twice while counting down adds exactly 60 seconds', () async {
      await record(0, start(TimerMode.normal));
      await record(1000, add30());
      await record(2000, add30());

      expect((await process()).timer(1).deadlineT, 360000);
    });

    test('is judged at the tap, not at processing time', () async {
      await record(0, start(TimerMode.normal));
      await process();
      await record(299000, add30());
      store.t = 900000;

      expect((await process()).timer(1).deadlineT, 330000);
    });

    test('twice from unset counts 60 seconds from the first tap', () async {
      await record(1000, add30());
      await record(2000, add30());

      expect((await process()).timer(1).deadlineT, 61000);
    });

    test('after the first ran out starts a new countdown', () async {
      await record(0, add30());
      await record(40000, add30());

      expect((await process()).timer(1).deadlineT, 70000);
    });

    test('after a reset starts a new countdown', () async {
      await record(0, add30());
      await record(1000, timerOperation(TimerAction.reset));
      await record(2000, add30());

      expect((await process()).timer(1).deadlineT, 32000);
    });
  });

  test('a linked timer counts from the stopwatch start', () async {
    await record(0, stopwatchOperation(StopwatchAction.start));
    await record(60000, start(TimerMode.linked));

    expect((await process()).timer(1).deadlineT, 300000);
  });

  test('starting a timer starts a stopped stopwatch', () async {
    await record(5000, start(TimerMode.normal));

    expect((await process()).stopwatch.runningSinceT, 5000);
  });

  test('resetting the stopwatch resets every timer but keeps modes', () async {
    await record(0, start(TimerMode.linked));
    await record(0, start(TimerMode.normal, number: 2));
    await record(1000, stopwatchOperation(StopwatchAction.reset));

    final state = await process();

    expect(state.stopwatch.isRunning, isFalse);
    expect(state.timers.values.where((timer) => timer.isSet), isEmpty);
    expect(state.timer(1).mode, TimerMode.linked);
  });

  test('restarting resets only the timers that ran out', () async {
    await record(0, add30());
    await record(0, start(TimerMode.normal, number: 2));
    await record(60000, stopwatchOperation(StopwatchAction.restart));

    final state = await process();

    expect(state.timer(1).isSet, isFalse);
    expect(state.timer(2).deadlineT, 300000);
    expect(state.stopwatch.runningSinceT, 60000);
  });

  test('pause, lap and setting the elapsed time', () async {
    await record(0, stopwatchOperation(StopwatchAction.start));
    await record(10000, stopwatchOperation(StopwatchAction.lap));
    await record(25000, stopwatchOperation(StopwatchAction.pause));

    final paused = (await process()).stopwatch;
    expect((paused.accumulatedMs, paused.lapStartMs), (25000, 10000));

    await record(
      30000,
      stopwatchOperation(
        StopwatchAction.setElapsed,
        value: const Duration(seconds: 90),
      ),
    );
    final set = (await process()).stopwatch;
    expect(
      (set.accumulatedMs, set.lapStartMs, set.isRunning),
      (
        90000,
        75000,
        false,
      ),
    );
  });

  test('a lap longer than the elapsed time set is cut to it', () async {
    await record(0, stopwatchOperation(StopwatchAction.start));
    await record(10000, stopwatchOperation(StopwatchAction.lap));
    await record(
      60000,
      stopwatchOperation(
        StopwatchAction.setElapsed,
        value: const Duration(seconds: 20),
      ),
    );

    final stopwatch = (await process()).stopwatch;
    expect((stopwatch.accumulatedMs, stopwatch.lapStartMs), (20000, 0));
  });

  test('an idle stopwatch has no lap', () async {
    await record(0, stopwatchOperation(StopwatchAction.start));
    await record(10000, stopwatchOperation(StopwatchAction.lap));
    await record(25000, stopwatchOperation(StopwatchAction.pause));
    await record(
      30000,
      stopwatchOperation(StopwatchAction.setElapsed, value: Duration.zero),
    );
    expect((await process()).stopwatch.lapStartMs, isNull);

    // Pressed before the screen showed the reset.
    await record(40000, stopwatchOperation(StopwatchAction.start));
    await record(50000, stopwatchOperation(StopwatchAction.reset));
    await record(50100, stopwatchOperation(StopwatchAction.lap));
    await record(60000, stopwatchOperation(StopwatchAction.start));
    expect((await process()).stopwatch.lapStartMs, isNull);

    // Started, lapped and paused before any time passed.
    await record(70000, stopwatchOperation(StopwatchAction.reset));
    await record(80000, stopwatchOperation(StopwatchAction.start));
    await record(80000, stopwatchOperation(StopwatchAction.lap));
    await record(80000, stopwatchOperation(StopwatchAction.pause));
    final stopwatch = (await process()).stopwatch;
    expect((stopwatch.isIdle, stopwatch.lapStartMs), (true, null));
  });

  test('each operation is applied once however often it runs', () async {
    await record(0, start(TimerMode.normal));
    await record(1000, add30());

    await process();
    final again = await process();

    expect(again.timer(1).deadlineT, 330000);
    expect(store.commits, 1);
  });

  test('retries when something was recorded in between', () async {
    await record(0, start(TimerMode.normal));
    var interrupted = false;
    store.beforeCommit = () async {
      if (interrupted) return;
      interrupted = true;
      await record(1000, add30());
    };

    expect((await process()).timer(1).deadlineT, 330000);
    expect(store.inbox, isEmpty);
  });

  test('gives up without losing anything while others keep writing', () async {
    await record(0, add30());
    store.beforeCommit = () async => store.revision++;

    expect(await processor.process(), isA<TimingBusy>());
    expect(store.inbox, hasLength(1));
  });

  test('drops only the operation it cannot read', () async {
    await record(
      0,
      const TimingOperation(kind: 'alarm', target: '1', action: 'ring'),
    );
    await record(0, start(TimerMode.normal, number: 9));
    await record(0, add30());

    expect((await process()).timer(1).deadlineT, 30000);
    expect(store.inbox, isEmpty);
  });

  test('leaves state it cannot read untouched', () async {
    store.state = {
      'stopwatch': {'accumulatedMs': 0},
      'timers': {
        '1': {'mode': 'sideways'},
      },
      'seenUncertainEpoch': 0,
    };
    await record(0, add30());

    final result = await processor.process() as TimingUnavailable;

    expect(result.snapshot, isA<StoreCorrupt>());
    expect(store.commits, 0);
    expect(store.inbox, hasLength(1));
  });

  test('passes on a store that cannot be used', () async {
    store.unavailable = const StoreNewerSchema(2);

    final result = await processor.process() as TimingUnavailable;

    expect(result.snapshot, isA<StoreNewerSchema>());
  });

  test('marks running items after an uncertain reboot, until reset', () async {
    await record(0, start(TimerMode.normal));
    await process();
    store.uncertainEpoch = 1;
    await record(1000, start(TimerMode.normal, number: 2));

    final marked = await process();

    expect(marked.stopwatch.uncertain, isTrue);
    expect(marked.timer(1).uncertain, isTrue);
    expect(marked.timer(2).uncertain, isFalse);

    await record(2000, stopwatchOperation(StopwatchAction.reset));
    final reset = await process();
    expect(reset.stopwatch.uncertain, isFalse);
    expect(reset.timer(1).uncertain, isFalse);
  });

  test('a timer linked to an uncertain stopwatch is uncertain too', () async {
    await record(0, start(TimerMode.linked));
    await process();
    store.uncertainEpoch = 1;
    await record(1000, start(TimerMode.linked, number: 2));
    await record(1000, start(TimerMode.normal, number: 3));

    final state = await process();

    expect(state.timer(2).uncertain, isTrue);
    expect(state.timer(3).uncertain, isFalse);
  });

  test('judges an operation recorded before the reboot by its side', () async {
    await record(0, start(TimerMode.normal));
    store.uncertainEpoch = 1;

    final state = await process();

    expect(state.timer(1).uncertain, isTrue);
    expect(state.stopwatch.uncertain, isTrue);
  });

  test('a pause recorded before the reboot stays exact', () async {
    await record(0, stopwatchOperation(StopwatchAction.start));
    await process();
    await record(5000, stopwatchOperation(StopwatchAction.pause));
    store.uncertainEpoch = 1;

    expect((await process()).stopwatch.uncertain, isFalse);
  });

  test('the deadline itself counts as run out', () async {
    await record(0, add30());
    await record(30000, add30());

    expect((await process()).timer(1).deadlineT, 60000);
  });

  test('quick start replaces a running timer and keeps its mode', () async {
    await record(0, start(TimerMode.linked));
    await record(
      1000,
      timerOperation(TimerAction.quickStart, duration: _halfMinute),
    );

    final timer = (await process()).timer(1);

    expect((timer.deadlineT, timer.mode), (31000, TimerMode.linked));
  });

  test('send records and applies', () async {
    final sent = await processor.send(add30());

    expect(sent.accepted, isTrue);
    expect((sent.result as TimingApplied).state.timer(1).deadlineT, 30000);
  });

  test('send still processes the backlog when the store is full', () async {
    await record(0, add30());
    store.full = true;

    final sent = await processor.send(add30());

    expect(sent.accepted, isFalse);
    expect(store.inbox, isEmpty);
  });

  test('send reports a store that cannot be used', () async {
    store.unavailable = const StoreCorrupt('bad');

    final sent = await processor.send(add30());

    expect(sent.accepted, isFalse);
    expect(sent.result, isA<TimingUnavailable>());
  });

  test('a value of the wrong type makes the store unusable', () async {
    await record(0, add30());
    store.inbox.single['seq'] = 'one';

    expect(await processor.process(), isA<TimingUnavailable>());
    expect(store.commits, 0);
  });

  test('drops an operation whose reboot count is unreadable', () async {
    await record(0, add30());
    store.inbox.single['epoch'] = 0.5;

    expect((await process()).timer(1).isSet, isFalse);
    expect(store.inbox, isEmpty);
  });

  test('rejects a fraction rather than cutting it off', () async {
    store.state = {
      'stopwatch': {'accumulatedMs': 1.5},
      'timers': <String, Object?>{},
      'seenUncertainEpoch': 0,
    };

    expect(await processor.process(), isA<TimingUnavailable>());
  });

  const stopwatch = {'accumulatedMs': 5000};
  const timers = {
    '1': {'mode': 'normal', 'deadlineT': 9000},
  };
  const incomplete = <String, Map<String, Object?>>{
    'the stopwatch': {'timers': timers, 'seenUncertainEpoch': 0},
    'the timers': {'stopwatch': stopwatch, 'seenUncertainEpoch': 0},
    'the elapsed time': {
      'stopwatch': <String, Object?>{},
      'timers': timers,
      'seenUncertainEpoch': 0,
    },
    'the reboot count': {'stopwatch': stopwatch, 'timers': timers},
  };
  for (final MapEntry(:key, :value) in incomplete.entries) {
    test('does not overwrite state missing $key', () async {
      store.state = value;
      await record(0, add30());

      expect(await processor.process(), isA<TimingUnavailable>());
      expect(store.commits, 0);
      expect(store.state, value);
      expect(store.inbox, hasLength(1));
    });
  }

  const flagged = <String, Map<String, Object?>>{
    'the stopwatch': {
      'stopwatch': {'accumulatedMs': 5000, 'uncertain': 'true'},
      'timers': timers,
      'seenUncertainEpoch': 0,
    },
    'a timer': {
      'stopwatch': stopwatch,
      'timers': {
        '1': {'mode': 'normal', 'deadlineT': 9000, 'uncertain': null},
      },
      'seenUncertainEpoch': 0,
    },
  };
  for (final MapEntry(:key, :value) in flagged.entries) {
    test('rejects an uncertain flag of the wrong type on $key', () async {
      store.state = value;
      await record(0, add30());

      expect(await processor.process(), isA<TimingUnavailable>());
      expect(store.commits, 0);
      expect(store.state, value);
      expect(store.inbox, hasLength(1));
    });
  }

  test('reads the document sample shared with the Kotlin tests', () async {
    final sample = jsonDecode(
      File(
        'packages/timing_store/test_data/document.json',
      ).readAsStringSync(),
    ) as Map<String, Object?>;
    store
      ..state = sample['state']! as Map<String, Object?>
      ..inbox.addAll(
        (sample['inbox']! as List).cast<Map<String, Object?>>(),
      );

    final state = await process();

    expect(state.timer(1).deadlineT, 120000);
    expect(state.stopwatch.elapsedMsAt(3000), 2000);
  });
}
