import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/core/persistence/shared_preferences_provider.dart';
import 'package:session_timer/features/keep_screen_on/keep_screen_on_controller.dart';
import 'package:session_timer/features/keep_screen_on/keep_screen_on_scheduler.dart';
import 'package:session_timer/features/keep_screen_on/screen_wake_lock.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _FlakyStore extends InMemorySharedPreferencesStore {
  _FlakyStore.withData(super.data) : super.withData();

  bool failNextWrite = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (failNextWrite) {
      failNextWrite = false;
      return Future.value(false);
    }
    return super.setValue(valueType, key, value);
  }
}

class _FakeWakeLock {
  final calls = <bool>[];
  Exception? error;

  Future<void> call({required bool enabled}) async {
    calls.add(enabled);
    final e = error;
    if (e != null) throw e;
  }
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  _FakeWakeLock wakeLock, {
  Map<String, Object> stored = const {},
}) async {
  SharedPreferences.setMockInitialValues(stored);
  final container = ProviderContainer(
    overrides: [screenWakeLockProvider.overrideWithValue(wakeLock.call)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const KeepScreenOnScheduler(child: SizedBox.shrink()),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

/// Walks the lifecycle through the intermediate states the engine reports,
/// so the binding sees a legal transition.
void _background(WidgetTester tester) {
  [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);
}

void _foreground(WidgetTester tester) {
  [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);
}

void main() {
  group('KeepScreenOnScheduler', () {
    testWidgets('turns the wake lock on by default', (tester) async {
      final wakeLock = _FakeWakeLock();
      await _pump(tester, wakeLock);

      expect(wakeLock.calls, [true]);
    });

    testWidgets('applies a stored OFF value without ever turning it on', (
      tester,
    ) async {
      final wakeLock = _FakeWakeLock();
      await _pump(tester, wakeLock, stored: {keepScreenOnKey: false});

      expect(wakeLock.calls, [false]);
    });

    testWidgets('follows the setting when it changes', (tester) async {
      final wakeLock = _FakeWakeLock();
      final container = await _pump(tester, wakeLock);

      await container
          .read(keepScreenOnControllerProvider.notifier)
          .setEnabled(enabled: false);
      await tester.pumpAndSettle();
      await container
          .read(keepScreenOnControllerProvider.notifier)
          .setEnabled(enabled: true);
      await tester.pumpAndSettle();

      expect(wakeLock.calls, [true, false, true]);
    });

    testWidgets('releases the wake lock when removed', (tester) async {
      final wakeLock = _FakeWakeLock();
      await _pump(tester, wakeLock);

      await tester.pumpWidget(const SizedBox.shrink());

      expect(wakeLock.calls.last, isFalse);
    });

    testWidgets('a platform failure does not break the app', (tester) async {
      final wakeLock = _FakeWakeLock()..error = Exception('no platform');
      await _pump(tester, wakeLock);

      expect(tester.takeException(), isNull);
      expect(wakeLock.calls, [true]);
    });

    testWidgets('releases when backgrounded and re-applies on resume', (
      tester,
    ) async {
      final wakeLock = _FakeWakeLock();
      await _pump(tester, wakeLock);

      _background(tester);
      await tester.pump();
      _foreground(tester);
      await tester.pump();

      expect(wakeLock.calls, [true, false, true]);
    });

    testWidgets('does not turn it on at resume when the setting is OFF', (
      tester,
    ) async {
      final wakeLock = _FakeWakeLock();
      await _pump(tester, wakeLock, stored: {keepScreenOnKey: false});

      _background(tester);
      await tester.pump();
      _foreground(tester);
      await tester.pump();

      expect(wakeLock.calls, everyElement(isFalse));
    });

    testWidgets('inactive alone does not release the lock', (tester) async {
      final wakeLock = _FakeWakeLock();
      await _pump(tester, wakeLock);

      tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.inactive,
      );
      await tester.pump();

      expect(wakeLock.calls, [true]);
    });

    testWidgets('a setting change while backgrounded waits for resume', (
      tester,
    ) async {
      final wakeLock = _FakeWakeLock();
      final container = await _pump(
        tester,
        wakeLock,
        stored: {keepScreenOnKey: false},
      );

      _background(tester);
      await tester.pump();
      await container
          .read(keepScreenOnControllerProvider.notifier)
          .setEnabled(enabled: true);
      await tester.pumpAndSettle();
      expect(wakeLock.calls, everyElement(isFalse));

      _foreground(tester);
      await tester.pump();

      expect(wakeLock.calls.last, isTrue);
    });

    testWidgets('does not apply while already backgrounded at mount', (
      tester,
    ) async {
      _background(tester);
      addTearDown(() => _foreground(tester));
      final wakeLock = _FakeWakeLock();
      await _pump(tester, wakeLock);

      expect(wakeLock.calls, everyElement(isFalse));

      _foreground(tester);
      await tester.pump();

      expect(wakeLock.calls.last, isTrue);
    });

    testWidgets('a failed save leaves the applied wake lock unchanged', (
      tester,
    ) async {
      final store = _FlakyStore.withData({'flutter.$keepScreenOnKey': false});
      SharedPreferencesStorePlatform.instance = store;
      SharedPreferences.resetStatic();
      final wakeLock = _FakeWakeLock();
      final container = ProviderContainer(
        overrides: [screenWakeLockProvider.overrideWithValue(wakeLock.call)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const KeepScreenOnScheduler(child: SizedBox.shrink()),
        ),
      );
      await tester.pumpAndSettle();
      expect(wakeLock.calls, [false]);

      store.failNextWrite = true;
      await container
          .read(keepScreenOnControllerProvider.notifier)
          .setEnabled(enabled: true);
      await tester.pumpAndSettle();

      expect(container.read(keepScreenOnControllerProvider).hasError, isTrue);
      // The error state still carries the last good value (OFF), so the
      // lock is never switched ON for a value that failed to save.
      expect(wakeLock.calls, everyElement(isFalse));
    });

    testWidgets('unmounting while the setting is still loading is safe', (
      tester,
    ) async {
      final wakeLock = _FakeWakeLock();
      final pending = Completer<SharedPreferences>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            screenWakeLockProvider.overrideWithValue(wakeLock.call),
            sharedPreferencesProvider.overrideWith((ref) => pending.future),
          ],
          child: const KeepScreenOnScheduler(child: SizedBox.shrink()),
        ),
      );
      expect(wakeLock.calls, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());

      expect(tester.takeException(), isNull);
      expect(wakeLock.calls, [false]);
    });
  });
}
