import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/core/timing/preferences_timing_store.dart';
import 'package:session_timer/core/timing/timing_platform.dart';
import 'package:session_timer/features/timer/timer_state.dart';
import 'package:session_timer/features/timing/timing_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:timing_store/timing_store.dart';

import '../../core/timing/fake_timing_store.dart';

const _fiveMinutes = Duration(minutes: 5);

class _FailingStore extends InMemorySharedPreferencesStore {
  _FailingStore() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  ProviderContainer open() {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container;
  }

  TimingController controllerOf(ProviderContainer container) =>
      container.read(timingControllerProvider.notifier);

  test('starts with nothing running', () async {
    final view = await open().read(timingControllerProvider.future);

    expect(view.state.stopwatch.isRunning, isFalse);
    expect(view.timerAt(DateTime.now()).isRunning, isFalse);
  });

  test('two toggles in a row start and then pause', () async {
    final container = open();
    final controller = controllerOf(container);

    await Future.wait([
      controller.toggleStopwatch(),
      controller.toggleStopwatch(),
    ]);

    final state = container.read(timingControllerProvider).value!.state;
    expect(state.stopwatch.isRunning, isFalse);
  });

  test('what was started is there for the next launch', () async {
    await controllerOf(open()).startTimer(1, TimerMode.normal, _fiveMinutes);

    final view = await open().read(timingControllerProvider.future);
    final now = DateTime.now();
    expect(view.state.stopwatch.isRunning, isTrue);
    expect(
      view.timerAt(now).remainingAt(now).inMilliseconds,
      closeTo(_fiveMinutes.inMilliseconds, 5000),
    );
  });

  test('resetting the stopwatch resets the timer', () async {
    final container = open();
    final controller = controllerOf(container);
    await controller.quickStart(1, _fiveMinutes);

    await controller.resetStopwatch();

    final state = container.read(timingControllerProvider).value!.state;
    expect(state.timer(1).isSet, isFalse);
    expect(state.stopwatch.isRunning, isFalse);
  });

  test('a change of the device clock is noticed on refresh', () async {
    var elapsed = 0;
    final store = PreferencesTimingStore(() => elapsed);
    final container = ProviderContainer(
      overrides: [
        timingPlatformProvider.overrideWithValue(
          TimingPlatform(store: store, elapsedMs: () => elapsed),
        ),
      ],
    );
    addTearDown(container.dispose);
    final before = await container.read(timingControllerProvider.future);

    // `T` runs on while the wall clock stays: as if the clock was set back.
    elapsed += 60000;
    await controllerOf(container).refresh();

    expect(container.read(timingControllerProvider).value, isNot(before));
  });

  test('a linked deadline before the start of T can still be read', () async {
    const elapsed = 1000;
    final store = PreferencesTimingStore(() => elapsed);
    ProviderContainer openSoonAfterStart() {
      final container = ProviderContainer(
        overrides: [
          timingPlatformProvider.overrideWithValue(
            TimingPlatform(store: store, elapsedMs: () => elapsed),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    final controller = controllerOf(openSoonAfterStart());
    await controller.setElapsed(const Duration(minutes: 30));
    await controller.startTimer(1, TimerMode.linked, _fiveMinutes);

    final view = await openSoonAfterStart().read(
      timingControllerProvider.future,
    );
    expect(view.state.timer(1).deadlineT, isNegative);
  });

  test('unreadable data is kept until the user starts over', () async {
    SharedPreferences.setMockInitialValues({
      preferencesTimingStoreKey: 'not json',
    });
    final container = open();

    await controllerOf(container).toggleStopwatch();

    final error = container.read(timingControllerProvider).error;
    expect(
      error,
      isA<TimingUnavailableException>().having(
        (e) => e.snapshot,
        'snapshot',
        isA<StoreCorrupt>(),
      ),
    );
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(preferencesTimingStoreKey), 'not json');

    await controllerOf(container).startOver();

    expect(container.read(timingControllerProvider).hasError, isFalse);
  });

  test('a failed save is reported and keeps the last value', () async {
    final container = open();
    await controllerOf(container).quickStart(1, _fiveMinutes);
    final previous = SharedPreferencesStorePlatform.instance;
    addTearDown(() => SharedPreferencesStorePlatform.instance = previous);
    SharedPreferencesStorePlatform.instance = _FailingStore();

    await controllerOf(container).resetTimer(1);

    final result = container.read(timingControllerProvider);
    expect(result.hasError, isTrue);
    expect(result.value!.state.timer(1).isSet, isTrue);
  });

  ProviderContainer openWith(FakeTimingStore store) {
    final container = ProviderContainer(
      overrides: [
        timingPlatformProvider.overrideWithValue(
          TimingPlatform(store: store, elapsedMs: () => store.t),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// Makes the next commit fail, as a full disk would.
  void failNextCommit(FakeTimingStore store) {
    store.beforeCommit = () async {
      store.beforeCommit = null;
      throw PlatformException(code: 'timing_store');
    };
  }

  bool isRunning(ProviderContainer container) =>
      container.read(timingControllerProvider).value!.state.stopwatch.isRunning;

  test('an operation that could not be applied is tried again', () async {
    final store = FakeTimingStore();
    final container = openWith(store);
    await container.read(timingControllerProvider.future);
    failNextCommit(store);

    await controllerOf(container).toggleStopwatch();
    expect(isRunning(container), isTrue);
    expect(store.inbox, isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 1500));

    expect(isRunning(container), isTrue);
    expect(store.inbox, isEmpty);
  });

  test('the next operation sees one that was still unapplied', () async {
    final store = FakeTimingStore();
    final container = openWith(store);
    await container.read(timingControllerProvider.future);
    failNextCommit(store);
    await controllerOf(container).toggleStopwatch();

    await controllerOf(container).toggleStopwatch();

    expect(isRunning(container), isFalse);
    expect(store.inbox, isEmpty);
  });

  test('operations keep their meaning while nothing can be applied', () async {
    final store = FakeTimingStore();
    final container = openWith(store);
    await container.read(timingControllerProvider.future);
    store.beforeCommit = () async =>
        throw PlatformException(code: 'timing_store');

    await controllerOf(container).toggleStopwatch();
    expect(isRunning(container), isTrue);
    await controllerOf(container).toggleStopwatch();

    expect(isRunning(container), isFalse);
    expect(store.inbox.map((o) => o['action']), ['start', 'pause']);
    store.beforeCommit = null;
    await controllerOf(container).refresh();
    expect(isRunning(container), isFalse);
    expect(store.inbox, isEmpty);
  });

  test(
    'a toggle is not recorded while what is recorded cannot be read',
    () async {
      final store = FakeTimingStore();
      final container = openWith(store);
      await container.read(timingControllerProvider.future);
      store.beforeCommit = () async =>
          throw PlatformException(code: 'timing_store');
      await controllerOf(container).toggleStopwatch();
      store.unreadable = true;

      await controllerOf(container).toggleStopwatch();

      expect(store.inbox.map((o) => o['action']), ['start']);
      expect(container.read(timingControllerProvider).hasError, isTrue);
    },
  );

  test('refreshing with nothing new keeps the same value', () async {
    final container = open();
    await controllerOf(container).quickStart(1, _fiveMinutes);
    var changes = 0;
    container.listen(timingControllerProvider, (_, _) => changes++);

    await controllerOf(container).refresh();

    expect(changes, 0);
  });
}
