import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/completion/completion_time_controller.dart';
import 'package:session_timer/features/completion/completion_time_state.dart';
import 'package:session_timer/features/flash/flash_event.dart';
import 'package:session_timer/features/flash/flash_point_config.dart';
import 'package:session_timer/features/flash/flash_points_controller.dart';
import 'package:session_timer/features/notifications/advance_notification_settings_controller.dart';
import 'package:session_timer/features/notifications/notification_event_source.dart';
import 'package:session_timer/features/schedule/session_event.dart';
import 'package:session_timer/features/schedule/session_event_controller.dart';
import 'package:session_timer/features/schedule/session_schedule_book.dart';
import 'package:session_timer/features/targets/time_target.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';
import 'package:session_timer/features/timer/timer_names_controller.dart';
import 'package:session_timer/features/timer/timer_state.dart';
import 'package:session_timer/features/timing/timing_controller.dart';
import 'package:session_timer/features/timing/timing_view.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timing_store/timing_store.dart';

import '../../support/timing.dart';

class _FixedCompletionController extends CompletionTimeController {
  _FixedCompletionController(this._value);
  final CompletionTimeState _value;
  @override
  Future<CompletionTimeState> build() async => _value;
}

class _PendingCompletionController extends CompletionTimeController {
  _PendingCompletionController(this._future);
  final Future<CompletionTimeState> _future;
  @override
  Future<CompletionTimeState> build() => _future;
}

class _ThrowingScheduleController extends SessionEventController {
  @override
  Future<SessionScheduleBook> build() async => throw StateError('load failed');
}

class _FailingTimingController extends TimingController {
  _FailingTimingController(this._error);
  final Exception _error;
  @override
  Future<TimingView> build() async => throw _error;
}

class _ThrowingTargetsController extends TimeTargetsController {
  @override
  Future<List<TimeTarget>> build() async => throw StateError('load failed');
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

List<FlashPointConfig> _allEnabled(List<int> minutes) => [
  for (final m in minutes) FlashPointConfig(minutes: m),
];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'combines completion, target, and every timer from all three '
    'sources, matching their own pure event-builder functions',
    () async {
      final completionTarget = DateTime(2099, 1, 1, 12);
      final timeTarget = DateTime(2099, 1, 1, 13);
      final timerTarget = DateTime(2099, 1, 1, 14);

      final completion = CompletionTimeState(
        targetEpochMs: completionTarget.millisecondsSinceEpoch,
      );
      final targets = [
        TimeTarget(id: 't1', epochMs: timeTarget.millisecondsSinceEpoch),
      ];
      final timer = TimerState(
        targetEpochMs: timerTarget.millisecondsSinceEpoch,
      );

      final container = ProviderContainer(
        overrides: [
          completionTimeControllerProvider.overrideWith(
            () => _FixedCompletionController(completion),
          ),
          timeTargetsControllerProvider.overrideWith(
            () => _FixedTargetsController(targets),
          ),
          ...fixedTiming(timer, others: {2: timer, 3: timer}),
          flashPointsControllerProvider.overrideWith(
            () => _FixedFlashPointsController(
              _allEnabled(defaultCompletionFlashPointsMinutes),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(completionTimeControllerProvider.future);
      await container.read(timeTargetsControllerProvider.future);
      await container.read(timingControllerProvider.future);
      await container.read(timerNamesControllerProvider.future);
      await container.read(flashPointsControllerProvider.future);
      await container.read(sessionEventControllerProvider.future);
      await container.read(
        advanceNotificationSettingsControllerProvider.future,
      );

      final actual = container
          .read(notificationCandidateEventsProvider)!
          .map((e) => e.id)
          .toSet();
      final expected = [
        ...completionFlashEvents(
          completion,
          defaultCompletionFlashPointsMinutes,
        ),
        ...targetFlashEvents(targets),
        for (final number in [1, 2, 3])
          ...timerFlashEvents(timer, number: number, title: ''),
      ].map((e) => e.id).toSet();

      expect(actual, expected);
    },
  );

  test('is empty when no source has a target set', () async {
    final container = ProviderContainer(
      overrides: [
        completionTimeControllerProvider.overrideWith(
          () => _FixedCompletionController(const CompletionTimeState()),
        ),
        timeTargetsControllerProvider.overrideWith(
          () => _FixedTargetsController(const []),
        ),
        ...fixedTiming(const TimerState()),
        flashPointsControllerProvider.overrideWith(
          () => _FixedFlashPointsController(
            _allEnabled(defaultCompletionFlashPointsMinutes),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(completionTimeControllerProvider.future);
    await container.read(timeTargetsControllerProvider.future);
    await container.read(timingControllerProvider.future);
    await container.read(timerNamesControllerProvider.future);
    await container.read(flashPointsControllerProvider.future);
    await container.read(sessionEventControllerProvider.future);
    await container.read(advanceNotificationSettingsControllerProvider.future);

    expect(container.read(notificationCandidateEventsProvider), isEmpty);
  });

  test(
    'excludes a completion point whose flash is off, and one whose flash is '
    'on but notify is off, while keeping one with both on',
    () async {
      final completionTarget = DateTime(2099, 1, 1, 12);
      final completion = CompletionTimeState(
        targetEpochMs: completionTarget.millisecondsSinceEpoch,
      );

      final container = ProviderContainer(
        overrides: [
          completionTimeControllerProvider.overrideWith(
            () => _FixedCompletionController(completion),
          ),
          timeTargetsControllerProvider.overrideWith(
            () => _FixedTargetsController(const []),
          ),
          ...fixedTiming(const TimerState()),
          flashPointsControllerProvider.overrideWith(
            () => _FixedFlashPointsController(const [
              FlashPointConfig(minutes: 10, flashEnabled: false),
              FlashPointConfig(minutes: 5, notifyEnabled: false),
              FlashPointConfig(minutes: 3),
            ]),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(completionTimeControllerProvider.future);
      await container.read(timeTargetsControllerProvider.future);
      await container.read(timingControllerProvider.future);
      await container.read(timerNamesControllerProvider.future);
      await container.read(flashPointsControllerProvider.future);
      await container.read(sessionEventControllerProvider.future);
      await container.read(
        advanceNotificationSettingsControllerProvider.future,
      );

      final ids = container
          .read(notificationCandidateEventsProvider)!
          .map((e) => e.id)
          .toSet();
      final epoch = completionTarget.millisecondsSinceEpoch;

      expect(ids, isNot(contains('completion:$epoch:10')));
      expect(ids, isNot(contains('completion:$epoch:5')));
      expect(ids, contains('completion:$epoch:3'));
    },
  );

  group('while a source has no value yet', () {
    ProviderContainer build({
      Completer<CompletionTimeState>? completion,
      bool targetsThrow = false,
    }) {
      final container = ProviderContainer(
        overrides: [
          completionTimeControllerProvider.overrideWith(
            () => completion == null
                ? _FixedCompletionController(const CompletionTimeState())
                : _PendingCompletionController(completion.future),
          ),
          timeTargetsControllerProvider.overrideWith(
            () => targetsThrow
                ? _ThrowingTargetsController()
                : _FixedTargetsController(const []),
          ),
          ...fixedTiming(const TimerState()),
          flashPointsControllerProvider.overrideWith(
            () => _FixedFlashPointsController(
              _allEnabled(defaultCompletionFlashPointsMinutes),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('is null (not empty) while a source is still loading', () async {
      final gate = Completer<CompletionTimeState>();
      // Keep the provider alive so it recomputes as sources resolve.
      final container = build(completion: gate)
        ..listen(notificationCandidateEventsProvider, (_, _) {});
      await container.read(timeTargetsControllerProvider.future);
      await container.read(timingControllerProvider.future);
      await container.read(timerNamesControllerProvider.future);
      await container.read(flashPointsControllerProvider.future);
      await container.read(sessionEventControllerProvider.future);
      await container.read(
        advanceNotificationSettingsControllerProvider.future,
      );

      expect(container.read(notificationCandidateEventsProvider), isNull);

      gate.complete(const CompletionTimeState());
      await container.read(completionTimeControllerProvider.future);

      expect(container.read(notificationCandidateEventsProvider), isEmpty);
    });

    test('stays null when a source failed its first load', () async {
      final container = build(targetsThrow: true)
        ..listen(notificationCandidateEventsProvider, (_, _) {});
      await expectLater(
        container.read(timeTargetsControllerProvider.future),
        throwsA(isA<StateError>()),
      );
      await container.read(completionTimeControllerProvider.future);
      await container.read(timingControllerProvider.future);
      await container.read(timerNamesControllerProvider.future);
      await container.read(flashPointsControllerProvider.future);
      await container.read(sessionEventControllerProvider.future);
      await container.read(
        advanceNotificationSettingsControllerProvider.future,
      );

      expect(container.read(notificationCandidateEventsProvider), isNull);
    });
  });

  test('the stopwatch alone does not register anything again', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    var changes = 0;
    container.listen(notificationCandidateEventsProvider, (_, _) => changes++);
    await container.read(completionTimeControllerProvider.future);
    await container.read(timeTargetsControllerProvider.future);
    await container.read(timingControllerProvider.future);
    await container.read(timerNamesControllerProvider.future);
    await container.read(flashPointsControllerProvider.future);
    await container.read(sessionEventControllerProvider.future);
    await container.read(advanceNotificationSettingsControllerProvider.future);
    await container.pump();
    final timing = container.read(timingControllerProvider.notifier);
    changes = 0;

    await timing.toggleStopwatch();
    await timing.refresh();
    await container.pump();
    expect(changes, 0);

    await timing.startTimer(1, TimerMode.normal, const Duration(minutes: 5));
    await container.pump();
    expect(changes, 1);
  });

  test('a change of any timer registers again', () async {
    final container = ProviderContainer(
      overrides: fixedTiming(const TimerState()),
    );
    addTearDown(container.dispose);
    var changes = 0;
    container.listen(notificationCandidateEventsProvider, (_, _) => changes++);
    await container.read(completionTimeControllerProvider.future);
    await container.read(timeTargetsControllerProvider.future);
    await container.read(timingControllerProvider.future);
    await container.read(timerNamesControllerProvider.future);
    await container.read(flashPointsControllerProvider.future);
    await container.read(sessionEventControllerProvider.future);
    await container.read(advanceNotificationSettingsControllerProvider.future);
    await container.pump();
    changes = 0;

    final timer = TimerState(
      targetEpochMs: DateTime(2099).millisecondsSinceEpoch,
    );
    (container.read(timingControllerProvider.notifier) as FixedTimingController)
        .setTimers({3: timer});
    await container.pump();

    expect(changes, 1);
    expect(
      container.read(notificationCandidateEventsProvider)!.map((e) => e.id),
      timerFlashEvents(timer, number: 3, title: '').map((e) => e.id),
    );
  });

  test('a renamed timer registers again under its new name', () async {
    final timer = TimerState(
      targetEpochMs: DateTime(2099).millisecondsSinceEpoch,
    );
    final container = ProviderContainer(
      overrides: fixedTiming(const TimerState(), others: {2: timer}),
    );
    addTearDown(container.dispose);
    container.listen(notificationCandidateEventsProvider, (_, _) {});
    await container.read(completionTimeControllerProvider.future);
    await container.read(timeTargetsControllerProvider.future);
    await container.read(timingControllerProvider.future);
    await container.read(timerNamesControllerProvider.future);
    await container.read(flashPointsControllerProvider.future);
    await container.read(sessionEventControllerProvider.future);
    await container.read(advanceNotificationSettingsControllerProvider.future);
    await container.pump();
    String label() =>
        container.read(notificationCandidateEventsProvider)!.first.label;
    expect(label(), 'タイマー2 終了です');

    await container
        .read(timerNamesControllerProvider.notifier)
        .setName(2, '休憩');
    await container.pump();

    expect(label(), '休憩 終了です');
  });

  group('when the first load of the timer fails', () {
    Future<List<FlashEvent>?> eventsAfter(Exception error) async {
      final container = ProviderContainer(
        overrides: [
          timingControllerProvider.overrideWith(
            () => _FailingTimingController(error),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(notificationCandidateEventsProvider, (_, _) {});
      await expectLater(
        container.read(timingControllerProvider.future),
        throwsA(anything),
      );
      await container.read(completionTimeControllerProvider.future);
      await container.read(timeTargetsControllerProvider.future);
      await container.read(flashPointsControllerProvider.future);
      await container.read(sessionEventControllerProvider.future);
      await container.read(
        advanceNotificationSettingsControllerProvider.future,
      );
      await container.pump();
      return container.read(notificationCandidateEventsProvider);
    }

    test('what is registered is left alone', () async {
      expect(await eventsAfter(PlatformException(code: 'busy')), isNull);
    });

    test('unusable data does not hold back the others', () async {
      const error = TimingUnavailableException(StoreCorrupt('broken'));

      expect(await eventsAfter(error), isEmpty);
    });
  });

  test(
    'includes the active 組 events as advance notices once enabled',
    () async {
      final container = ProviderContainer(
        overrides: [
          completionTimeControllerProvider.overrideWith(
            () => _FixedCompletionController(const CompletionTimeState()),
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
      final schedule = container.read(sessionEventControllerProvider.notifier);
      await container.read(sessionEventControllerProvider.future);
      await schedule.addEvent(SessionEventType.weekend, DateTime(2099, 2, 14));
      final settings = container.read(
        advanceNotificationSettingsControllerProvider.notifier,
      );
      await container.read(
        advanceNotificationSettingsControllerProvider.future,
      );
      await container.read(completionTimeControllerProvider.future);
      await container.read(timeTargetsControllerProvider.future);
      await container.read(timingControllerProvider.future);
      await container.read(timerNamesControllerProvider.future);
      await container.read(flashPointsControllerProvider.future);
      expect(container.read(notificationCandidateEventsProvider), isEmpty);

      await settings.setTypeEnabled(SessionEventType.weekend, enabled: true);
      await settings.addDaysBefore(7);

      expect(
        container
            .read(notificationCandidateEventsProvider)!
            .map((e) => e.label),
        ['7日後: 1WE（2/14(土)）'],
      );
    },
  );

  test(
    'a schedule that fails to load does not hold back flash events',
    () async {
      final completionTarget = DateTime(2099, 1, 1, 12);
      final completion = CompletionTimeState(
        targetEpochMs: completionTarget.millisecondsSinceEpoch,
      );
      final container = ProviderContainer(
        overrides: [
          completionTimeControllerProvider.overrideWith(
            () => _FixedCompletionController(completion),
          ),
          timeTargetsControllerProvider.overrideWith(
            () => _FixedTargetsController(const []),
          ),
          ...fixedTiming(const TimerState()),
          flashPointsControllerProvider.overrideWith(
            () => _FixedFlashPointsController(const [
              FlashPointConfig(minutes: 3),
            ]),
          ),
          sessionEventControllerProvider.overrideWith(
            _ThrowingScheduleController.new,
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(notificationCandidateEventsProvider, (_, _) {});
      await container.read(completionTimeControllerProvider.future);
      await container.read(timeTargetsControllerProvider.future);
      await container.read(timingControllerProvider.future);
      await container.read(timerNamesControllerProvider.future);
      await container.read(flashPointsControllerProvider.future);
      await container.read(
        advanceNotificationSettingsControllerProvider.future,
      );
      await container
          .read(sessionEventControllerProvider.future)
          .then(
            (_) {},
            onError: (_) {},
          );

      final ids = container
          .read(notificationCandidateEventsProvider)!
          .map((e) => e.id);
      expect(
        ids,
        contains('completion:${completionTarget.millisecondsSinceEpoch}:3'),
      );
    },
  );
}
