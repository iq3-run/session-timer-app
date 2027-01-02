import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/core/clock/device_clock.dart';
import 'package:session_timer/core/clock/load_moment.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';
import 'package:session_timer/features/completion/completion_time_controller.dart';
import 'package:session_timer/features/flash/flash_event.dart';
import 'package:session_timer/features/flash/flash_point_config.dart';
import 'package:session_timer/features/flash/flash_points_controller.dart';
import 'package:session_timer/features/flash/flash_queue_controller.dart';
import 'package:session_timer/features/targets/time_target.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import '../../support/fake_clock.dart';

/// How far the device clock is ahead, and so what a sync answers.
const _ahead = Duration(hours: 1);

/// The right time at the start of each test.
final int _startMs = fakeClockStartMs - _ahead.inMilliseconds;

int _in(int minutes) => _startMs + Duration(minutes: minutes).inMilliseconds;

String _targetsJson(Map<String, int> minutesById) => jsonEncode([
  for (final MapEntry(:key, :value) in minutesById.entries)
    TimeTarget(id: key, epochMs: _in(value)).toJson(),
]);

String _pointsJson(Iterable<int> minutes) => jsonEncode([
  for (final m in minutes) FlashPointConfig(minutes: m).toJson(),
]);

/// Reads like the one it replaces, but cannot be written to.
class _ReadOnlyStore extends InMemorySharedPreferencesStore {
  _ReadOnlyStore({this.throws = false}) : super.empty();

  final bool throws;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      throws ? throw Exception('read-only') : false;
}

void main() {
  late FakeDevice device;
  late FakeClockReferenceStore store;
  late Duration ahead;

  setUp(() {
    device = FakeDevice();
    store = FakeClockReferenceStore();
    ahead = _ahead;
  });

  /// The device clock is an hour slow instead; [_in] still counts from the
  /// right time.
  void setSlow() {
    device.deviceMs = _startMs - const Duration(hours: 1).inMilliseconds;
    ahead = -const Duration(hours: 1);
  }

  ProviderContainer start(Map<String, Object> stored) {
    SharedPreferences.setMockInitialValues(stored);
    final container = ProviderContainer(
      overrides: [
        deviceClockProvider.overrideWithValue(device.clock),
        clockReferenceStoreProvider.overrideWithValue(store),
        ntpOffsetFetcherProvider.overrideWithValue(
          (host, {required timeout}) async => -ahead.inMilliseconds,
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// Reads [provider] and keeps listening, as the app's schedulers do: a
  /// provider nobody listens to is paused.
  Future<T> watch<T>(
    ProviderContainer container,
    AsyncNotifierProvider<AsyncNotifier<T>, T> provider,
  ) {
    container.listen(provider, (_, _) {});
    return container.read(provider.future);
  }

  Future<void> sync(ProviderContainer container) async {
    await container
        .read(ntpSyncControllerProvider.notifier)
        .syncNow(defaultNtpServerHost);
    await pumpEventQueue();
  }

  Future<Object?> storedAt(String key) async =>
      (await SharedPreferences.getInstance()).get(key);

  test(
    'the moment of loading does not move, its time can be corrected',
    () async {
      final container = start({});
      final moment = await container.read(loadMomentProvider)();
      device.pass(const Duration(minutes: 5));
      expect(moment.time.millisecondsSinceEpoch, fakeClockStartMs);

      await sync(container);

      expect(moment.time.millisecondsSinceEpoch, _startMs);
      expect(moment.wasCertain, isFalse);
      expect(container.read(clockIsCertainProvider), isTrue);
    },
  );

  test('a correction from before a reboot is not certain', () async {
    await sync(start({}));
    store.boot = 2;
    final container = start({});
    await container.read(ntpSyncControllerProvider.future);

    expect(container.read(clockIsCertainProvider), isFalse);
  });

  group('the completion time', () {
    Future<int?> shown(ProviderContainer container) async => (await watch(
      container,
      completionTimeControllerProvider,
    )).targetEpochMs;

    test('that only seems past is stored on, and back after a sync', () async {
      final container = start({completionTimeEpochMsKey: _in(30)});
      expect(await shown(container), isNull);
      expect(await storedAt(completionTimeEpochMsKey), _in(30));

      await sync(container);

      expect(await shown(container), _in(30));
    });

    test('is back even if it passed while waiting for the sync', () async {
      final container = start({completionTimeEpochMsKey: _in(30)});
      await shown(container);
      device.pass(const Duration(minutes: 40));

      await sync(container);

      expect(await shown(container), _in(30));
    });

    test('that is really past stays unset, without being erased', () async {
      final container = start({completionTimeEpochMsKey: _in(-1)});
      await shown(container);

      await sync(container);

      expect(await shown(container), isNull);
      expect(await storedAt(completionTimeEpochMsKey), _in(-1));
    });

    test('does not come back over what the user did meanwhile', () async {
      final container = start({completionTimeEpochMsKey: _in(30)});
      await shown(container);
      final notifier = container.read(
        completionTimeControllerProvider.notifier,
      );
      await notifier.setTarget(DateTime.fromMillisecondsSinceEpoch(_in(200)));
      await sync(container);
      expect(await shown(container), _in(200));

      final cleared = start({completionTimeEpochMsKey: _in(30)});
      store.text = null;
      await shown(cleared);
      await cleared.read(completionTimeControllerProvider.notifier).clear();
      await sync(cleared);
      expect(await shown(cleared), isNull);
    });

    test('that only seems ahead is unset after a sync', () async {
      setSlow();
      final container = start({completionTimeEpochMsKey: _in(-30)});
      expect(await shown(container), _in(-30));

      await sync(container);

      expect(await shown(container), isNull);
    });

    test('that the user set meanwhile stays, whatever the clock', () async {
      setSlow();
      final container = start({completionTimeEpochMsKey: _in(-40)});
      await shown(container);
      await container
          .read(completionTimeControllerProvider.notifier)
          .setTarget(DateTime.fromMillisecondsSinceEpoch(_in(-30)));

      await sync(container);

      expect(await shown(container), _in(-30));
    });

    test('set while the last sync is being read is not overwritten', () async {
      final reading = Completer<void>();
      store.beforeRead = () => reading.future;
      final container = start({completionTimeEpochMsKey: _in(200)});
      final loading = shown(container);
      await pumpEventQueue();
      await container
          .read(completionTimeControllerProvider.notifier)
          .setTarget(DateTime.fromMillisecondsSinceEpoch(_in(300)));
      reading.complete();
      await loading;
      await pumpEventQueue();

      expect(await shown(container), _in(300));
    });

    test('is judged by the saved sync, not by the device clock', () async {
      await sync(start({}));
      final container = start({completionTimeEpochMsKey: _in(30)});

      expect(await shown(container), _in(30));
    });
  });

  group('time targets', () {
    Future<List<String>> shown(ProviderContainer container) async => [
      for (final t in await watch(container, timeTargetsControllerProvider))
        t.id,
    ];

    final stored = {
      timeTargetsJsonKey: _targetsJson({'later': 90, 'soon': 30, 'past': -5}),
    };

    test('that only seem past are back after a sync, in order', () async {
      final container = start(stored);
      expect(await shown(container), ['later']);
      expect(await storedAt(timeTargetsJsonKey), stored[timeTargetsJsonKey]);

      await sync(container);

      expect(await shown(container), ['soon', 'later']);
      expect(await storedAt(timeTargetsJsonKey), stored[timeTargetsJsonKey]);
    });

    test('survive a change made before the sync, and a restart', () async {
      final container = start(stored);
      await shown(container);
      await container
          .read(timeTargetsControllerProvider.notifier)
          .addTarget(DateTime.fromMillisecondsSinceEpoch(_in(120)));

      final again = start({
        timeTargetsJsonKey: (await storedAt(timeTargetsJsonKey))!,
      });
      await shown(again);
      await sync(again);

      expect(await shown(again), hasLength(3));
      expect((await shown(again)).first, 'soon');
    });

    test('a change made after the sync drops what is really past', () async {
      final container = start(stored);
      await shown(container);
      await sync(container);
      await container
          .read(timeTargetsControllerProvider.notifier)
          .removeTarget('later');

      expect(
        await storedAt(timeTargetsJsonKey),
        _targetsJson({'soon': 30}),
      );
    });

    test(
      'a hidden one replaced or removed by its id does not return',
      () async {
        final container = start(stored);
        await shown(container);
        final notifier = container.read(timeTargetsControllerProvider.notifier);
        await notifier.upsertTarget(
          'soon',
          DateTime.fromMillisecondsSinceEpoch(_in(150)),
        );
        await sync(container);
        expect(await shown(container), ['later', 'soon']);

        store.text = null;
        final removed = start(stored);
        await shown(removed);
        await removed
            .read(timeTargetsControllerProvider.notifier)
            .removeTarget('soon');
        await sync(removed);
        expect(await shown(removed), ['later']);
      },
    );

    test('that only seem ahead are gone after a sync, unless edited', () async {
      setSlow();
      final container = start({
        timeTargetsJsonKey: _targetsJson({'old': -30, 'edited': -20, 'n': 9}),
      });
      expect(await shown(container), ['old', 'edited', 'n']);
      await container
          .read(timeTargetsControllerProvider.notifier)
          .updateTarget(
            'edited',
            DateTime.fromMillisecondsSinceEpoch(_in(-10)),
          );

      await sync(container);

      expect(await shown(container), ['edited', 'n']);
    });

    test('a removal that could not be stored changes nothing', () async {
      final container = start(stored);
      await shown(container);
      final notifier = container.read(timeTargetsControllerProvider.notifier);
      final working = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = _ReadOnlyStore();
      await notifier.removeTarget('soon');
      SharedPreferencesStorePlatform.instance = working;
      await notifier.addTarget(DateTime.fromMillisecondsSinceEpoch(_in(120)));

      expect(
        await storedAt(timeTargetsJsonKey),
        allOf(contains('"soon"'), contains('"later"')),
      );
    });

    test('only so many that seem past are kept, the newest', () async {
      final container = start({
        timeTargetsJsonKey: _targetsJson({
          for (var i = 1; i <= 60; i++) 't$i': -i,
        }),
      });
      await shown(container);
      await container
          .read(timeTargetsControllerProvider.notifier)
          .addTarget(DateTime.fromMillisecondsSinceEpoch(_in(120)));

      final json = (await storedAt(timeTargetsJsonKey))! as String;
      expect(jsonDecode(json), hasLength(51));
      expect(json, allOf(contains('"t50"'), isNot(contains('"t51"'))));
    });

    test('a sync while nobody is listening is caught up with', () async {
      final container = start(stored);
      final subscription = container.listen(
        timeTargetsControllerProvider,
        (_, _) {},
      );
      await container.read(timeTargetsControllerProvider.future);
      // What a full-screen page over the home screen does.
      subscription.pause();
      await sync(container);
      subscription.resume();
      await pumpEventQueue();

      expect(await shown(container), ['soon', 'later']);
    });

    test('a sync that lands while loading is not missed', () async {
      final container = start(stored);
      final loading = watch(container, timeTargetsControllerProvider);
      await sync(container);
      await loading;

      expect(await shown(container), ['soon', 'later']);
    });
  });

  group('flash points', () {
    Future<Set<int>> shown(ProviderContainer container) async => {
      for (final p in await watch(container, flashPointsControllerProvider))
        p.minutes,
    };
    final defaults = defaultCompletionFlashPointsMinutes.toSet();
    final without90 = {...defaults}..remove(90);

    // 99 minutes before is 21 minutes away, but seems 39 minutes ago.
    Map<String, Object> stored({int completion = 120}) => {
      completionTimeEpochMsKey: _in(completion),
      flashPointsMinutesJsonKey: _pointsJson([...without90, 99]),
    };

    test('never changed are the defaults, also after a restart', () async {
      for (final known in [false, true]) {
        final container = start({});
        if (known) await sync(container);
        expect(await shown(container), defaults);
        expect(await storedAt(flashPointsMinutesJsonKey), isNull);

        final again = start({completionTimeEpochMsKey: _in(600)});
        expect(await shown(again), defaults);
        await sync(again);
        expect(await shown(again), defaults);
      }
    });

    test('all removed by the user stay removed', () async {
      final container = start({
        completionTimeEpochMsKey: _in(600),
        flashPointsMinutesJsonKey: '[]',
      });
      expect(await shown(container), isEmpty);
    });

    test('a wrong clock neither drops nor revives any for good', () async {
      final container = start(stored());
      expect(await shown(container), defaults);
      expect(
        await storedAt(flashPointsMinutesJsonKey),
        _pointsJson([...without90, 99]),
      );

      await sync(container);

      expect(await shown(container), {...without90, 99});
      expect(
        await storedAt(flashPointsMinutesJsonKey),
        _pointsJson([...without90, 99]),
      );
    });

    test('what a clock that is certain revives is stored', () async {
      await sync(start({}));
      await shown(
        start({flashPointsMinutesJsonKey: _pointsJson(without90)}),
      );
      final json = (await storedAt(flashPointsMinutesJsonKey))!;

      final again = start({
        completionTimeEpochMsKey: _in(600),
        flashPointsMinutesJsonKey: json,
      });

      expect(await shown(again), defaults);
    });

    test('what turns out right after a sync is stored too', () async {
      final container = start({
        flashPointsMinutesJsonKey: _pointsJson(without90),
      });
      await shown(container);
      await sync(container);

      expect(
        await storedAt(flashPointsMinutesJsonKey),
        contains('"minutes":90'),
      );
    });

    test('are judged with a completion time that is back as well', () async {
      final without30 = {...defaults}..remove(30);
      final container = start({
        completionTimeEpochMsKey: _in(50),
        flashPointsMinutesJsonKey: _pointsJson(without30),
      });
      // Without a completion time, every default returns.
      expect(await shown(container), defaults);

      await sync(container);

      expect(await shown(container), without30);
    });

    test('a change made before the sync stores no guess', () async {
      final container = start(stored());
      await shown(container);
      await container.read(flashPointsControllerProvider.notifier).addPoint(7);

      expect(
        jsonDecode((await storedAt(flashPointsMinutesJsonKey))! as String),
        jsonDecode(_pointsJson([...without90, 7, 99])),
      );
      await sync(container);
      expect(await shown(container), {...without90, 7, 99});
    });

    test('a sync undoes nothing the user did', () async {
      // Removed by hand while no completion time was set.
      var container = start({});
      await shown(container);
      await container
          .read(flashPointsControllerProvider.notifier)
          .removePoint(30);
      await sync(container);
      expect(await shown(container), isNot(contains(30)));

      // One that was dropped, added again and removed.
      store.text = null;
      container = start(stored());
      await shown(container);
      final notifier = container.read(flashPointsControllerProvider.notifier);
      await notifier.addPoint(99);
      await notifier.removePoint(99);
      // One that was revived, then changed.
      await notifier.setNotifyEnabled(90, enabled: false);
      await sync(container);
      expect(await shown(container), defaults);
    });

    test('a completion time set meanwhile does not count', () async {
      var container = start(stored());
      await shown(container);
      await container
          .read(completionTimeControllerProvider.notifier)
          .setTarget(DateTime.fromMillisecondsSinceEpoch(_in(95)));
      await sync(container);
      expect(await shown(container), {...without90, 99});

      store.text = null;
      container = start({flashPointsMinutesJsonKey: _pointsJson(without90)});
      await shown(container);
      await container
          .read(completionTimeControllerProvider.notifier)
          .setTarget(DateTime.fromMillisecondsSinceEpoch(_in(600)));
      await sync(container);
      expect(await shown(container), defaults);
    });

    test('are all kept by a completion time that had really passed', () async {
      setSlow();
      final container = start({
        completionTimeEpochMsKey: _in(-30),
        flashPointsMinutesJsonKey: _pointsJson([...defaults, 99]),
      });
      // 30 minutes ahead by the slow clock, so 99 before seems past.
      expect(await shown(container), defaults);

      await sync(container);

      expect(await shown(container), {...defaults, 99});
    });

    test('a sync that lands while loading is not missed', () async {
      final container = start(stored());
      final loading = shown(container);
      await sync(container);
      await loading;
      await pumpEventQueue();

      expect(await shown(container), {...without90, 99});
    });

    // One step at a time, and from a sync well before the load to one well
    // after it: what the load reads can be from both sides of the sync.
    for (final slow in [false, true]) {
      test('a sync at any step of loading comes to the same, '
          'device clock ${slow ? 'slow' : 'ahead'}', () async {
        final without30 = {...defaults}..remove(30);
        // Passed 30 minutes ago: no completion time, so every default returns.
        final expected = {...slow ? defaults : without30, 40};
        final wrong = <String>[];
        for (var steps = -60; steps < 60; steps++) {
          Future<void> pass(int microtasks) async {
            for (var i = 0; i < microtasks; i++) {
              await Future<void>.value();
            }
          }

          device = FakeDevice();
          store = FakeClockReferenceStore();
          if (slow) setSlow();
          final container = start({
            completionTimeEpochMsKey: _in(slow ? -30 : 50),
            flashPointsMinutesJsonKey: _pointsJson([...without30, 40]),
          });
          final syncing = pass(steps).then((_) => sync(container));
          await pass(-steps);
          container.listen(completionTimeControllerProvider, (_, _) {});
          await shown(container);
          await syncing;

          final points = await shown(container);
          final json = (await storedAt(flashPointsMinutesJsonKey))! as String;
          final saved = {
            for (final p in jsonDecode(json) as List)
              (p as Map<String, Object?>)['minutes']! as int,
          };
          if (!setEquals(points, expected) || !setEquals(saved, expected)) {
            wrong.add('$steps: shown $points, stored $saved');
          }
        }
        expect(wrong, isEmpty);
      });
    }

    /// What a settings import does: a new list in storage, then a reload.
    Future<void> import(ProviderContainer container, Set<int> points) async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(flashPointsMinutesJsonKey, _pointsJson(points));
      await container
          .read(flashPointsControllerProvider.notifier)
          .reloadFromStorage();
    }

    test('imported while the time is overdue are all kept', () async {
      await sync(start({}));
      final container = start({completionTimeEpochMsKey: _in(10)});
      await shown(container);
      device.pass(const Duration(minutes: 20));

      await import(container, {...defaults, 40});

      expect(await shown(container), {...defaults, 40});
      expect(
        await storedAt(flashPointsMinutesJsonKey),
        contains('"minutes":40'),
      );
    });

    test('imported after the time could not be stored are kept', () async {
      final container = start({});
      await shown(container);
      container.listen(completionTimeControllerProvider, (_, _) {});
      final working = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = _ReadOnlyStore();
      await container
          .read(completionTimeControllerProvider.notifier)
          .setTarget(DateTime.fromMillisecondsSinceEpoch(_in(600)));
      SharedPreferencesStorePlatform.instance = working;
      expect(container.read(completionTimeControllerProvider).hasError, isTrue);

      await import(container, {...defaults, 77});
      await container.read(flashPointsControllerProvider.notifier).addPoint(7);

      expect(await shown(container), {...defaults, 77, 7});
      expect(
        await storedAt(flashPointsMinutesJsonKey),
        contains('"minutes":77'),
      );
    });

    test('a change that could not be stored gives up nothing', () async {
      final container = start(stored());
      await shown(container);
      final notifier = container.read(flashPointsControllerProvider.notifier);
      final working = SharedPreferencesStorePlatform.instance;
      SharedPreferencesStorePlatform.instance = _ReadOnlyStore();
      await notifier.addPoint(99);
      SharedPreferencesStorePlatform.instance = working;
      await notifier.addPoint(7);

      expect(
        await storedAt(flashPointsMinutesJsonKey),
        contains('"minutes":99'),
      );
    });

    test('are shown even if what the rules changed cannot be stored', () async {
      await sync(start({}));
      final container = start({
        flashPointsMinutesJsonKey: _pointsJson(without90),
      });
      final working = SharedPreferencesStorePlatform.instance;
      addTearDown(() => SharedPreferencesStorePlatform.instance = working);
      // Read before the store is replaced; only the write is to fail.
      await SharedPreferences.getInstance();
      SharedPreferencesStorePlatform.instance = _ReadOnlyStore(throws: true);
      // A failed load is tried again, and would then succeed.
      final failures = <Object>[];
      container.listen(flashPointsControllerProvider, (_, next) {
        if (next.error case final error?) failures.add(error);
      });

      expect(await shown(container), defaults);
      expect(failures, isEmpty);
    });

    for (final broken in ['[120, 90]', '{', '{}']) {
      test('"$broken" in storage reads as the defaults', () async {
        final container = start({
          completionTimeEpochMsKey: _in(600),
          flashPointsMinutesJsonKey: broken,
        });
        expect(await shown(container), defaults);
      });
    }

    test('a later sync does not apply the rules again', () async {
      final container = start(stored());
      await shown(container);
      await sync(container);
      device.pass(const Duration(minutes: 30));

      await sync(container);

      expect(await shown(container), {...without90, 99});
    });
  });

  // Nothing else keeps the time up to date here, as `NtpClockFollower` does in
  // the app.
  test('a completion time that is back does not count as flashed', () async {
    final container = start({completionTimeEpochMsKey: _in(40)})
      ..listen(flashQueueControllerProvider, (_, _) {});
    await pumpEventQueue();

    await sync(container);

    final fired = container.read(flashQueueControllerProvider).firedIds;
    final minutes = {for (final id in fired) int.parse(id.split(':').last)};
    expect(minutes, {120, 90, 60, 45});
  });
}
