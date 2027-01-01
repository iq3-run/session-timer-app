import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/core/lifecycle/app_foreground.dart';
import 'package:session_timer/features/completion/completion_time_controller.dart';
import 'package:session_timer/features/completion/completion_time_state.dart';
import 'package:session_timer/features/flash/flash_event.dart';
import 'package:session_timer/features/flash/flash_point_config.dart';
import 'package:session_timer/features/flash/flash_points_controller.dart';
import 'package:session_timer/features/flash/flash_queue_controller.dart';
import 'package:session_timer/features/notifications/notification_service.dart';
import 'package:session_timer/features/targets/time_target.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';
import 'package:session_timer/features/timer/timer_state.dart';
import 'package:session_timer/features/timing/timing_controller.dart';

import '../../support/timing.dart';

class _FixedCompletionController extends CompletionTimeController {
  _FixedCompletionController(this._value);
  final CompletionTimeState _value;
  @override
  Future<CompletionTimeState> build() async => _value;
}

class _MutableCompletionController extends CompletionTimeController {
  @override
  Future<CompletionTimeState> build() async => const CompletionTimeState();

  void setEpoch(int? epochMs) {
    state = AsyncData(CompletionTimeState(targetEpochMs: epochMs));
  }
}

class _FixedTargetsController extends TimeTargetsController {
  _FixedTargetsController(this._value);
  final List<TimeTarget> _value;
  @override
  Future<List<TimeTarget>> build() async => _value;
}

class _FixedFlashPointsController extends FlashPointsController {
  _FixedFlashPointsController(this._value);
  final List<FlashPointConfig> _value;
  @override
  Future<List<FlashPointConfig>> build() async => _value;
}

class _MutableFlashPointsController extends FlashPointsController {
  _MutableFlashPointsController(this._initial);
  final List<FlashPointConfig> _initial;
  @override
  Future<List<FlashPointConfig>> build() async => _initial;

  void setPoints(List<FlashPointConfig> points) => state = AsyncData(points);
}

/// Records [cancelForEvent] calls instead of reaching the plugin.
class _RecordingNotificationService extends NotificationService {
  _RecordingNotificationService() : super(FlutterLocalNotificationsPlugin());

  final List<String> cancelledEventIds = [];

  @override
  Future<void> cancelForEvent(FlashEvent event) async {
    cancelledEventIds.add(event.id);
  }
}

Future<ProviderContainer> _buildContainer({
  required StreamController<DateTime> clock,
  NotificationService? notificationService,
  bool inForeground = true,
  List<TimeTarget> targets = const [],
  CompletionTimeState completion = const CompletionTimeState(),
  TimerState timer = const TimerState(),
  Map<int, TimerState> otherTimers = const {},
  // Empty by default so tests aren't crowded with the 12 default
  // completion-countdown points unless a test opts in.
  List<FlashPointConfig> flashPoints = const [],
}) async {
  final container = ProviderContainer(
    overrides: [
      nowProvider.overrideWith((ref) => clock.stream),
      appInForegroundProvider.overrideWithValue(() => inForeground),
      if (notificationService != null)
        notificationServiceProvider.overrideWithValue(notificationService),
      completionTimeControllerProvider.overrideWith(
        () => _FixedCompletionController(completion),
      ),
      timeTargetsControllerProvider.overrideWith(
        () => _FixedTargetsController(targets),
      ),
      ...fixedTiming(timer, others: otherTimers),
      flashPointsControllerProvider.overrideWith(
        () => _FixedFlashPointsController(flashPoints),
      ),
    ],
  );
  // Resolve the four (fake) async source controllers before the clock
  // starts ticking, so FlashQueueController's first real build sees the
  // test's data instead of racing its own loading state.
  await container.read(completionTimeControllerProvider.future);
  await container.read(timeTargetsControllerProvider.future);
  await container.read(timingControllerProvider.future);
  await container.read(flashPointsControllerProvider.future);
  // Keep the queue controller (and therefore nowProvider) subscribed for the
  // whole test, matching the always-on widget tree in the real app.
  container.listen(flashQueueControllerProvider, (_, _) {});
  return container;
}

Future<void> _tick(StreamController<DateTime> clock, DateTime now) async {
  clock.add(now);
  await Future<void>.delayed(Duration.zero);
}

void main() {
  group('FlashQueueController notification suppression (#95)', () {
    final target = DateTime(2099, 1, 1, 12);

    Future<
      (
        ProviderContainer,
        StreamController<DateTime>,
        _RecordingNotificationService,
      )
    >
    setUpSuppression({bool inForeground = true}) async {
      final clock = StreamController<DateTime>.broadcast();
      addTearDown(clock.close);
      final service = _RecordingNotificationService();
      final container = await _buildContainer(
        clock: clock,
        notificationService: service,
        inForeground: inForeground,
        targets: [
          TimeTarget(id: 't1', epochMs: target.millisecondsSinceEpoch),
        ],
      );
      addTearDown(container.dispose);
      return (container, clock, service);
    }

    test('cancels the notification once the flash window opens', () async {
      final (container, clock, service) = await setUpSuppression();

      await _tick(clock, target.subtract(const Duration(seconds: 2)));
      container.read(flashQueueControllerProvider); // let it rebuild

      expect(service.cancelledEventIds, [
        'target:t1:${target.millisecondsSinceEpoch}:0',
      ]);
    });

    test('does not cancel while the app is not in the foreground '
        '(nobody sees the flash, so the notification must stay)', () async {
      final (container, clock, service) = await setUpSuppression(
        inForeground: false,
      );

      await _tick(clock, target.subtract(const Duration(seconds: 2)));
      container.read(flashQueueControllerProvider); // let it rebuild

      expect(service.cancelledEventIds, isEmpty);
    });

    test('does not cancel before the window opens', () async {
      final (container, clock, service) = await setUpSuppression();

      await _tick(clock, target.subtract(const Duration(seconds: 10)));
      container.read(flashQueueControllerProvider); // let it rebuild

      expect(service.cancelledEventIds, isEmpty);
    });

    test('does not cancel an event whose instant already passed '
        '(its notification was delivered while backgrounded)', () async {
      final (container, clock, service) = await setUpSuppression();

      await _tick(clock, target.add(const Duration(seconds: 5)));
      container.read(flashQueueControllerProvider); // let it rebuild

      expect(service.cancelledEventIds, isEmpty);
    });

    test('cancels once per event, not on every tick', () async {
      final (container, clock, service) = await setUpSuppression();

      await _tick(clock, target.subtract(const Duration(seconds: 2)));
      container.read(flashQueueControllerProvider); // let it rebuild
      await _tick(clock, target.subtract(const Duration(seconds: 1)));
      container.read(flashQueueControllerProvider);

      expect(service.cancelledEventIds, hasLength(1));
    });
  });

  group('with several timers', () {
    final target = DateTime(2099, 1, 1, 12);
    final timer = TimerState(targetEpochMs: target.millisecondsSinceEpoch);
    final inWindow = target.subtract(const Duration(seconds: 2));

    String exactId(int number) =>
        'timer:$number:${target.millisecondsSinceEpoch}:0';

    Future<
      (
        ProviderContainer,
        StreamController<DateTime>,
        _RecordingNotificationService,
      )
    >
    setUpTimers(Map<int, TimerState> others) async {
      final clock = StreamController<DateTime>.broadcast();
      addTearDown(clock.close);
      final service = _RecordingNotificationService();
      final container = await _buildContainer(
        clock: clock,
        notificationService: service,
        timer: timer,
        otherTimers: others,
      );
      addTearDown(container.dispose);
      await _tick(clock, inWindow);
      container.read(flashQueueControllerProvider); // let it rebuild
      return (container, clock, service);
    }

    test('two ending together flash once and cancel both notices', () async {
      final (container, _, service) = await setUpTimers({2: timer});

      expect(
        service.cancelledEventIds,
        unorderedEquals([exactId(1), exactId(2)]),
      );
      final queue = container.read(flashQueueControllerProvider.notifier);
      expect(container.read(flashQueueControllerProvider).active, isNotNull);
      queue.advance();
      expect(container.read(flashQueueControllerProvider).active, isNull);
    });

    for (final reset in [1, 2]) {
      test('a flash merged with that of timer $reset outlives its reset while '
          'both wait', () async {
        final clock = StreamController<DateTime>.broadcast();
        addTearDown(clock.close);
        final service = _RecordingNotificationService();
        final waiting = TimerState(
          targetEpochMs: target
              .add(const Duration(milliseconds: 1500))
              .millisecondsSinceEpoch,
        );
        final container = await _buildContainer(
          clock: clock,
          notificationService: service,
          targets: [
            TimeTarget(id: 't1', epochMs: target.millisecondsSinceEpoch),
          ],
          timer: waiting,
          otherTimers: {2: waiting},
        );
        addTearDown(container.dispose);
        await _tick(clock, target.subtract(const Duration(seconds: 1)));
        expect(
          container.read(flashQueueControllerProvider).active?.id,
          startsWith('target:'),
        );
        expect(service.cancelledEventIds, hasLength(3));

        final kept = reset == 1 ? 2 : 1;
        (container.read(timingControllerProvider.notifier)
                as FixedTimingController)
            .setTimers({reset: const TimerState(), kept: waiting});
        await container.pump();
        container.read(flashQueueControllerProvider); // let it rebuild
        // Kept as it was, not entered a second time.
        expect(service.cancelledEventIds, hasLength(3));
        final queue = container.read(flashQueueControllerProvider.notifier)
          ..advance();

        expect(
          container.read(flashQueueControllerProvider).active?.id,
          'timer:$kept:${waiting.targetEpochMs}:0',
        );
        queue.advance();
        expect(container.read(flashQueueControllerProvider).active, isNull);
      });
    }

    group('one merged into the playing flash', () {
      final later = TimerState(
        targetEpochMs: target
            .add(const Duration(milliseconds: 800))
            .millisecondsSinceEpoch,
      );
      final between = target.add(const Duration(milliseconds: 400));

      Future<ProviderContainer> setUpPlaying() async {
        final (container, _, service) = await setUpTimers({2: later});
        expect(
          container.read(flashQueueControllerProvider).active?.id,
          exactId(1),
        );
        expect(service.cancelledEventIds, hasLength(2));
        return container;
      }

      test('plays on return if only its own moment is still ahead', () async {
        final container = await setUpPlaying();

        final queue = container.read(flashQueueControllerProvider.notifier)
          ..dropElapsed(now: between);

        expect(
          container.read(flashQueueControllerProvider).active?.id,
          'timer:2:${later.targetEpochMs}:0',
        );
        queue.advance();
        expect(container.read(flashQueueControllerProvider).active, isNull);
      });

      test('plays on return too when it joined after the flash had '
          'started', () async {
        final clock = StreamController<DateTime>.broadcast();
        addTearDown(clock.close);
        final service = _RecordingNotificationService();
        final container = await _buildContainer(
          clock: clock,
          notificationService: service,
          timer: timer,
          otherTimers: {2: later},
        );
        addTearDown(container.dispose);
        await _tick(clock, target.subtract(const Duration(milliseconds: 2500)));
        container.read(flashQueueControllerProvider); // let it rebuild
        expect(service.cancelledEventIds, [exactId(1)]);
        await _tick(clock, target.subtract(const Duration(seconds: 2)));
        container.read(flashQueueControllerProvider);
        expect(service.cancelledEventIds, hasLength(2));
        // One more rebuild, which must not forget it.
        await _tick(clock, target.subtract(const Duration(seconds: 1)));
        container
          ..read(flashQueueControllerProvider)
          ..read(flashQueueControllerProvider.notifier)
              .dropElapsed(now: between);

        expect(
          container.read(flashQueueControllerProvider).active?.id,
          'timer:2:${later.targetEpochMs}:0',
        );
      });

      test('does not play by itself once the flash has finished', () async {
        final container = await setUpPlaying();

        container.read(flashQueueControllerProvider.notifier).advance();

        expect(container.read(flashQueueControllerProvider).active, isNull);
      });

      test('is forgotten when its timer is reset', () async {
        final container = await setUpPlaying();

        (container.read(timingControllerProvider.notifier)
                as FixedTimingController)
            .setTimers({1: timer, 2: const TimerState()});
        await container.pump();
        expect(
          container.read(flashQueueControllerProvider).active?.id,
          exactId(1),
        );
        container
            .read(flashQueueControllerProvider.notifier)
            .dropElapsed(now: between);

        expect(container.read(flashQueueControllerProvider).active, isNull);
      });
    });

    test('changing one does not flash another again', () async {
      final (container, clock, service) = await setUpTimers(const {});
      expect(service.cancelledEventIds, [exactId(1)]);

      (container.read(
        timingControllerProvider.notifier,
      ) as FixedTimingController).setTimers({
        1: timer,
        2: TimerState(
          targetEpochMs: target
              .add(const Duration(hours: 1))
              .millisecondsSinceEpoch,
        ),
      });
      await _tick(clock, inWindow.add(const Duration(seconds: 1)));

      expect(
        container.read(flashQueueControllerProvider).firedIds,
        contains(exactId(1)),
      );
      expect(service.cancelledEventIds, [exactId(1)]);
    });

    test('resetting one clears only its own fired state', () async {
      final (container, clock, service) = await setUpTimers({2: timer});

      (container.read(
        timingControllerProvider.notifier,
      ) as FixedTimingController).setTimers({1: timer, 2: const TimerState()});
      await _tick(clock, inWindow.add(const Duration(seconds: 1)));

      final fired = container.read(flashQueueControllerProvider).firedIds;
      expect(fired, contains(exactId(1)));
      expect(fired.where((id) => id.startsWith('timer:2:')), isEmpty);
      // Cleared state would be entered, and its notice cancelled, again.
      expect(
        service.cancelledEventIds.where((id) => id == exactId(1)),
        hasLength(1),
      );
    });
  });

  test('a queued timer flash follows a new NTP offset', () async {
    final clock = StreamController<DateTime>.broadcast();
    addTearDown(clock.close);
    final target = DateTime(2099, 1, 1, 12);
    final timerTarget = target.add(const Duration(seconds: 2));
    var offset = Duration.zero;
    final container = ProviderContainer(
      overrides: [
        appInForegroundProvider.overrideWithValue(() => false),
        nowProvider.overrideWith((ref) => clock.stream),
        completionTimeControllerProvider.overrideWith(
          () => _FixedCompletionController(const CompletionTimeState()),
        ),
        timeTargetsControllerProvider.overrideWith(
          () => _FixedTargetsController([
            TimeTarget(id: 't1', epochMs: target.millisecondsSinceEpoch),
          ]),
        ),
        ...fixedTiming(
          TimerState(targetEpochMs: timerTarget.millisecondsSinceEpoch),
          now: target,
          correctedNow: () => target.add(offset),
        ),
        flashPointsControllerProvider.overrideWith(
          () => _FixedFlashPointsController(const []),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(completionTimeControllerProvider.future);
    await container.read(timeTargetsControllerProvider.future);
    await container.read(timingControllerProvider.future);
    await container.read(flashPointsControllerProvider.future);
    container.listen(flashQueueControllerProvider, (_, _) {});
    final openBoth = target.subtract(const Duration(milliseconds: 500));

    await _tick(clock, openBoth);
    // The queue is built with the old offset before it changes.
    expect(
      container.read(flashQueueControllerProvider).active?.id,
      startsWith('target:'),
    );
    offset = const Duration(seconds: 10);
    await _tick(clock, openBoth.add(const Duration(milliseconds: 1)));
    // Reading rebuilds the queue with the tick before it is advanced.
    container.read(flashQueueControllerProvider);
    container.read(flashQueueControllerProvider.notifier).advance();

    expect(
      container.read(flashQueueControllerProvider).active?.instant,
      timerTarget.add(const Duration(seconds: 10)),
    );
  });

  group('FlashQueueController.dropElapsed', () {
    final soon = DateTime(2099, 1, 1, 12);
    final later = soon.add(const Duration(milliseconds: 2700));

    Future<ProviderContainer> setUpTwoFlashes(
      StreamController<DateTime> clock, {
      List<TimeTarget> others = const [],
    }) async {
      final container = await _buildContainer(
        clock: clock,
        targets: [
          TimeTarget(id: 'soon', epochMs: soon.millisecondsSinceEpoch),
          TimeTarget(id: 'later', epochMs: later.millisecondsSinceEpoch),
          ...others,
        ],
      );
      addTearDown(container.dispose);
      // Both windows are open (the second is queued behind the first).
      await _tick(clock, soon.subtract(const Duration(milliseconds: 100)));
      expect(
        container.read(flashQueueControllerProvider).active?.id,
        startsWith('target:soon'),
      );
      return container;
    }

    test('drops the playing flash whose instant has passed and promotes '
        'the queued one that is still ahead', () async {
      final clock = StreamController<DateTime>.broadcast();
      addTearDown(clock.close);
      final container = await setUpTwoFlashes(clock);

      container
          .read(flashQueueControllerProvider.notifier)
          .dropElapsed(now: soon.add(const Duration(seconds: 1)));

      expect(
        container.read(flashQueueControllerProvider).active?.id,
        startsWith('target:later'),
      );
    });

    test('plays a merged flash that is still ahead when the one it was merged '
        'into has passed', () async {
      final clock = StreamController<DateTime>.broadcast();
      addTearDown(clock.close);
      final between = later.subtract(const Duration(milliseconds: 800));
      final container = await setUpTwoFlashes(
        clock,
        others: [
          TimeTarget(id: 'between', epochMs: between.millisecondsSinceEpoch),
        ],
      );

      container
          .read(flashQueueControllerProvider.notifier)
          .dropElapsed(now: between.add(const Duration(milliseconds: 400)));

      expect(
        container.read(flashQueueControllerProvider).active?.id,
        startsWith('target:later'),
      );
    });

    test('keeps everything while no instant has passed', () async {
      final clock = StreamController<DateTime>.broadcast();
      addTearDown(clock.close);
      final container = await setUpTwoFlashes(clock);

      container
          .read(flashQueueControllerProvider.notifier)
          .dropElapsed(now: soon.subtract(const Duration(milliseconds: 50)));

      expect(
        container.read(flashQueueControllerProvider).active?.id,
        startsWith('target:soon'),
      );
    });

    test('clears everything once every instant has passed', () async {
      final clock = StreamController<DateTime>.broadcast();
      addTearDown(clock.close);
      final container = await setUpTwoFlashes(clock);

      container
          .read(flashQueueControllerProvider.notifier)
          .dropElapsed(now: later.add(const Duration(seconds: 1)));

      expect(container.read(flashQueueControllerProvider).active, isNull);
    });
  });

  group('FlashQueueController', () {
    test('does not fire before the window opens', () async {
      final clock = StreamController<DateTime>.broadcast();
      addTearDown(clock.close);
      final target = DateTime(2099, 1, 1, 12);
      final container = await _buildContainer(
        clock: clock,
        targets: [
          TimeTarget(id: 't1', epochMs: target.millisecondsSinceEpoch),
        ],
      );
      addTearDown(container.dispose);

      // Well before even the earliest (15分前) pre-notify window opens, so
      // none of the target's 7 candidate events (exact + 6 pre-notify) have
      // entered their window yet.
      await _tick(clock, target.subtract(const Duration(minutes: 20)));

      final state = container.read(flashQueueControllerProvider);
      expect(state.active, isNull);
      expect(state.firedIds, isEmpty);
    });

    test(
      'activates once now enters the [instant - duration, instant] window',
      () async {
        final clock = StreamController<DateTime>.broadcast();
        addTearDown(clock.close);
        final target = DateTime(2099, 1, 1, 12);
        final container = await _buildContainer(
          clock: clock,
          targets: [
            TimeTarget(id: 't1', epochMs: target.millisecondsSinceEpoch),
          ],
        );
        addTearDown(container.dispose);

        await _tick(clock, target.subtract(const Duration(seconds: 2)));

        final state = container.read(flashQueueControllerProvider);
        expect(
          state.active?.id,
          'target:t1:${target.millisecondsSinceEpoch}:0',
        );
      },
    );

    test(
      'marks a missed window (long background gap) as fired without '
      'activating',
      () async {
        final clock = StreamController<DateTime>.broadcast();
        addTearDown(clock.close);
        final target = DateTime(2099, 1, 1, 12);
        final container = await _buildContainer(
          clock: clock,
          targets: [
            TimeTarget(id: 't1', epochMs: target.millisecondsSinceEpoch),
          ],
        );
        addTearDown(container.dispose);

        await _tick(clock, target.add(const Duration(minutes: 5)));

        final state = container.read(flashQueueControllerProvider);
        expect(state.active, isNull);
        expect(
          state.firedIds,
          contains('target:t1:${target.millisecondsSinceEpoch}:0'),
        );
      },
    );

    test('merges two events within 1s into a single active flash', () async {
      final clock = StreamController<DateTime>.broadcast();
      addTearDown(clock.close);
      final t0 = DateTime(2099, 1, 1, 12);
      final container = await _buildContainer(
        clock: clock,
        completion: CompletionTimeState(
          targetEpochMs: t0.millisecondsSinceEpoch,
        ),
        targets: [TimeTarget(id: 't1', epochMs: t0.millisecondsSinceEpoch)],
      );
      addTearDown(container.dispose);

      await _tick(clock, t0);

      // Both the exact-completion event and the coincident time target are
      // due at t0; they must collapse into one active flash, not two — if
      // they hadn't merged, a single advance() below would still leave the
      // second one active.
      expect(container.read(flashQueueControllerProvider).active, isNotNull);
      container.read(flashQueueControllerProvider.notifier).advance();
      expect(container.read(flashQueueControllerProvider).active, isNull);
    });

    test(
      'queues events more than 1s apart and plays them in order without '
      'dropping either',
      () async {
        final clock = StreamController<DateTime>.broadcast();
        addTearDown(clock.close);
        final t0 = DateTime(2099, 1, 1, 12);
        final t1Instant = t0.add(const Duration(seconds: 2));
        final container = await _buildContainer(
          clock: clock,
          targets: [
            TimeTarget(id: 't1', epochMs: t0.millisecondsSinceEpoch),
            TimeTarget(id: 't2', epochMs: t1Instant.millisecondsSinceEpoch),
          ],
        );
        addTearDown(container.dispose);

        await _tick(clock, t0);

        final first = container.read(flashQueueControllerProvider).active;
        expect(first?.id, 'target:t1:${t0.millisecondsSinceEpoch}:0');

        container.read(flashQueueControllerProvider.notifier).advance();
        final second = container.read(flashQueueControllerProvider).active;
        expect(
          second?.id,
          'target:t2:${t1Instant.millisecondsSinceEpoch}:0',
        );
      },
    );

    test(
      'plays events in chronological order even when they become due in a '
      'different order (e.g. resuming after a long background gap)',
      () async {
        final clock = StreamController<DateTime>.broadcast();
        addTearDown(clock.close);
        final early = DateTime(2099, 1, 1, 12);
        final mid = early.add(const Duration(milliseconds: 500));
        final late = early.add(const Duration(seconds: 3));
        // Listed out of chronological order — 'late' is due first in this
        // list — to prove admission sorts by instant instead of trusting
        // source order.
        final container = await _buildContainer(
          clock: clock,
          targets: [
            TimeTarget(id: 'late', epochMs: late.millisecondsSinceEpoch),
            TimeTarget(id: 'early', epochMs: early.millisecondsSinceEpoch),
            TimeTarget(id: 'mid', epochMs: mid.millisecondsSinceEpoch),
          ],
        );
        addTearDown(container.dispose);

        // All three windows are simultaneously open only exactly at `early`
        // (its window ends there, `late`'s window starts there, and `mid`'s
        // spans right through it).
        await _tick(clock, early);

        final first = container.read(flashQueueControllerProvider).active;
        expect(first?.id, 'target:early:${early.millisecondsSinceEpoch}:0');

        container.read(flashQueueControllerProvider.notifier).advance();
        final second = container.read(flashQueueControllerProvider).active;
        expect(second?.id, 'target:late:${late.millisecondsSinceEpoch}:0');
      },
    );

    test(
      'reselecting the same completion time after clearing it fires again, '
      'instead of being silently suppressed by stale fired state',
      () async {
        final clock = StreamController<DateTime>.broadcast();
        addTearDown(clock.close);
        final target = DateTime(2099, 1, 1, 12);
        final completionController = _MutableCompletionController();
        final container = ProviderContainer(
          overrides: [
            appInForegroundProvider.overrideWithValue(() => true),
            nowProvider.overrideWith((ref) => clock.stream),
            completionTimeControllerProvider.overrideWith(
              () => completionController,
            ),
            timeTargetsControllerProvider.overrideWith(
              () => _FixedTargetsController(const []),
            ),
            ...fixedTiming(const TimerState()),
            flashPointsControllerProvider.overrideWith(
              () => _FixedFlashPointsController(const []),
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(completionTimeControllerProvider.future);
        await container.read(timeTargetsControllerProvider.future);
        await container.read(timingControllerProvider.future);
        await container.read(flashPointsControllerProvider.future);
        container.listen(flashQueueControllerProvider, (_, _) {});
        final id = 'completion:${target.millisecondsSinceEpoch}:0';

        completionController.setEpoch(target.millisecondsSinceEpoch);
        await _tick(clock, target);
        expect(container.read(flashQueueControllerProvider).active?.id, id);
        container.read(flashQueueControllerProvider.notifier).advance();

        completionController.setEpoch(null);
        await Future<void>.delayed(Duration.zero);
        completionController.setEpoch(target.millisecondsSinceEpoch);
        await _tick(clock, target);

        expect(container.read(flashQueueControllerProvider).active?.id, id);
      },
    );

    test(
      'a flash-disabled completion point never activates, even once its '
      'window is due',
      () async {
        final clock = StreamController<DateTime>.broadcast();
        addTearDown(clock.close);
        final target = DateTime(2099, 1, 1, 12);
        final container = await _buildContainer(
          clock: clock,
          completion: CompletionTimeState(
            targetEpochMs: target.millisecondsSinceEpoch,
          ),
          flashPoints: const [
            FlashPointConfig(minutes: 5, flashEnabled: false),
          ],
        );
        addTearDown(container.dispose);

        await _tick(clock, target.subtract(const Duration(minutes: 5)));

        final state = container.read(flashQueueControllerProvider);
        expect(state.active, isNull);
        expect(state.firedIds, isEmpty);
      },
    );

    test(
      'a queued (not yet active) completion point is dropped once its flash '
      'is disabled, instead of firing anyway when promoted',
      () async {
        final clock = StreamController<DateTime>.broadcast();
        addTearDown(clock.close);
        final target = DateTime(2099, 1, 1, 12);
        final completionEpoch = target.millisecondsSinceEpoch;
        // The '5' point's window opens 2s after the target's, so a single
        // tick at the target's instant admits both — more than the 1s merge
        // threshold apart, so the target is promoted to active and the
        // completion point is left queued behind it.
        final targetInstant = target
            .subtract(const Duration(minutes: 5))
            .subtract(const Duration(seconds: 2));
        final flashPointsController = _MutableFlashPointsController(const [
          FlashPointConfig(minutes: 5),
        ]);
        final container = ProviderContainer(
          overrides: [
            appInForegroundProvider.overrideWithValue(() => true),
            nowProvider.overrideWith((ref) => clock.stream),
            completionTimeControllerProvider.overrideWith(
              () => _FixedCompletionController(
                CompletionTimeState(targetEpochMs: completionEpoch),
              ),
            ),
            timeTargetsControllerProvider.overrideWith(
              () => _FixedTargetsController([
                TimeTarget(
                  id: 't1',
                  epochMs: targetInstant.millisecondsSinceEpoch,
                ),
              ]),
            ),
            ...fixedTiming(const TimerState()),
            flashPointsControllerProvider.overrideWith(
              () => flashPointsController,
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(completionTimeControllerProvider.future);
        await container.read(timeTargetsControllerProvider.future);
        await container.read(timingControllerProvider.future);
        await container.read(flashPointsControllerProvider.future);
        container.listen(flashQueueControllerProvider, (_, _) {});

        await _tick(clock, targetInstant);
        expect(
          container.read(flashQueueControllerProvider).active?.id,
          'target:t1:${targetInstant.millisecondsSinceEpoch}:0',
        );

        flashPointsController.setPoints(const [
          FlashPointConfig(minutes: 5, flashEnabled: false),
        ]);
        await Future<void>.delayed(Duration.zero);
        // Reading the provider (not just `.notifier`) forces any pending
        // rebuild from the setPoints mutation above to flush before
        // advance() inspects `_queue` — otherwise advance() could act on a
        // stale, not-yet-purged queue.
        container.read(flashQueueControllerProvider);

        container.read(flashQueueControllerProvider.notifier).advance();
        final afterAdvance = container.read(flashQueueControllerProvider);
        expect(afterAdvance.active, isNull);

        // Past the disabled point's own original instant (target - 5min),
        // but well short of the always-on exact-completion event at
        // `target` itself — isolates "the disabled point specifically never
        // resurfaces" from that unrelated always-fires event.
        await _tick(
          clock,
          target
              .subtract(const Duration(minutes: 5))
              .add(
                const Duration(seconds: 1),
              ),
        );
        // The disabled point was already marked "window entered" back when
        // it was first admitted into `_queue` during the initial tick —
        // `_admit` records that unconditionally before the merge/queue
        // decision, so its id staying in `firedIds` here is expected, not a
        // sign the purge failed. `active` staying null is the real check.
        expect(container.read(flashQueueControllerProvider).active, isNull);
      },
    );
  });
}
