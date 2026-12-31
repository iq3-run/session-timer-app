import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/core/timing/preferences_timing_store.dart';
import 'package:session_timer/features/timer/timer_state.dart';
import 'package:session_timer/features/timing/timing_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:timing_store/timing_store.dart';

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
    await controllerOf(open()).startTimer(TimerMode.normal, _fiveMinutes);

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
    await controller.quickStart(_fiveMinutes);

    await controller.resetStopwatch();

    final state = container.read(timingControllerProvider).value!.state;
    expect(state.timer(1).isSet, isFalse);
    expect(state.stopwatch.isRunning, isFalse);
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
    await controllerOf(container).quickStart(_fiveMinutes);
    final previous = SharedPreferencesStorePlatform.instance;
    addTearDown(() => SharedPreferencesStorePlatform.instance = previous);
    SharedPreferencesStorePlatform.instance = _FailingStore();

    await controllerOf(container).resetTimer();

    final result = container.read(timingControllerProvider);
    expect(result.hasError, isTrue);
    expect(result.value!.state.timer(1).isSet, isTrue);
  });

  test('refreshing with nothing new keeps the same value', () async {
    final container = open();
    await controllerOf(container).quickStart(_fiveMinutes);
    var changes = 0;
    container.listen(timingControllerProvider, (_, _) => changes++);

    await controllerOf(container).refresh();

    expect(changes, 0);
  });
}
