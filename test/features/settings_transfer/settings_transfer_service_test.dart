import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/analog_clock/analog_clock_controller.dart';
import 'package:session_timer/features/auto_dim/auto_dim_settings_controller.dart';
import 'package:session_timer/features/flash/flash_points_controller.dart';
import 'package:session_timer/features/keep_screen_on/keep_screen_on_controller.dart';
import 'package:session_timer/features/minutes_later/minutes_later_controller.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:session_timer/features/schedule/session_event.dart';
import 'package:session_timer/features/schedule/session_event_controller.dart';
import 'package:session_timer/features/session_plan/session_plan_controller.dart';
import 'package:session_timer/features/settings_transfer/settings_bundle.dart';
import 'package:session_timer/features/settings_transfer/settings_transfer_service.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';
import 'package:session_timer/features/timer/timer_names_controller.dart';
import 'package:session_timer/features/timer/timer_state.dart';
import 'package:session_timer/features/timing/timing_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import '../schedule/read_events.dart';

/// Fails the writes numbered in [failOn] (1-based), like a full disk.
class _FlakyStore extends InMemorySharedPreferencesStore {
  _FlakyStore.empty() : super.empty();

  final failOn = <int>{};
  final throwOn = <int>{};
  int writes = 0;

  /// Makes the next write take this long, so it is still in flight when
  /// something else writes.
  Duration? delayNext;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    final delay = delayNext;
    if (delay != null) {
      delayNext = null;
      await Future<void>.delayed(delay);
    }
    writes++;
    if (throwOn.contains(writes)) throw StateError('disk error');
    if (failOn.contains(writes)) return Future.value(false);
    return super.setValue(valueType, key, value);
  }
}

ProviderContainer _device() {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container;
}

/// Lets every controller finish its first load, which writes its cleaned-up
/// value, so a test that counts writes starts after those.
Future<void> _warm(ProviderContainer device) => Future.wait([
  device.read(keepScreenOnControllerProvider.future),
  device.read(autoDimSettingsControllerProvider.future),
  device.read(analogClockControllerProvider.future),
  device.read(flashPointsControllerProvider.future),
]);

Future<SettingsBundle> _bundleFrom(String text) async {
  final result = parseBundle(text);
  expect(result.error, isNull);
  return result.bundle!;
}

final _future = DateTime(2099, 5, 1, 9);

const _onlyTimer2 = PanelLayout(
  columns: 1,
  rows: 1,
  placements: [
    PanelPlacement(
      id: 1,
      kind: PanelKind.timer,
      col: 0,
      row: 0,
      colSpan: 1,
      rowSpan: 1,
      number: 2,
    ),
  ],
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('settings and data set on one device arrive on another', () async {
    // The first device.
    final from = _device();
    await from
        .read(keepScreenOnControllerProvider.notifier)
        .setEnabled(
          enabled: false,
        );
    await from
        .read(autoDimSettingsControllerProvider.notifier)
        .setDelaySeconds(
          45,
        );
    await from
        .read(timeTargetsControllerProvider.notifier)
        .addTarget(
          _future,
          title: '本番',
        );
    await from
        .read(sessionEventControllerProvider.notifier)
        .addEvent(
          SessionEventType.orientation,
          DateTime(2099, 5, 2),
        );
    final text = await from
        .read(settingsTransferServiceProvider)
        .export(groups: TransferGroup.values.toSet());

    // A fresh device with nothing on it.
    SharedPreferences.setMockInitialValues({});
    final to = _device();
    final result = await to
        .read(settingsTransferServiceProvider)
        .apply(
          await _bundleFrom(text),
          groups: {TransferGroup.settings, TransferGroup.data},
        );

    expect(result.ok, isTrue);
    expect(await to.read(keepScreenOnControllerProvider.future), isFalse);
    expect(
      (await to.read(autoDimSettingsControllerProvider.future)).delaySeconds,
      45,
    );
    final targets = await to.read(timeTargetsControllerProvider.future);
    expect(targets.single.title, '本番');
    expect(targets.single.epochMs, _future.millisecondsSinceEpoch);
    expect(await readEvents(to), hasLength(1));
  });

  test(
    'an import replaces: what the bundle lacks goes back to default',
    () async {
      final device = _device();
      await device
          .read(keepScreenOnControllerProvider.notifier)
          .setEnabled(
            enabled: false,
          );
      await device
          .read(autoDimSettingsControllerProvider.notifier)
          .setDelaySeconds(
            90,
          );
      final empty = await _bundleFrom(
        encodeBundle(
          read: (_) => null,
          now: DateTime(2026),
          groups: {TransferGroup.settings},
        ),
      );

      final result = await device
          .read(settingsTransferServiceProvider)
          .apply(empty, groups: {TransferGroup.settings});

      expect(result.ok, isTrue);
      expect(
        await device.read(keepScreenOnControllerProvider.future),
        defaultKeepScreenOn,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(keepScreenOnKey), isFalse);
    },
  );

  test('only the chosen groups are touched', () async {
    final from = _device();
    await from
        .read(keepScreenOnControllerProvider.notifier)
        .setEnabled(
          enabled: false,
        );
    final text = await from
        .read(settingsTransferServiceProvider)
        .export(groups: TransferGroup.values.toSet());

    SharedPreferences.setMockInitialValues({});
    final to = _device();
    await to.read(timeTargetsControllerProvider.notifier).addTarget(_future);
    // The bundle's (empty) data group would clear the targets if it applied.
    final result = await to
        .read(settingsTransferServiceProvider)
        .apply(await _bundleFrom(text), groups: {TransferGroup.settings});

    expect(result.ok, isTrue);
    expect(await to.read(keepScreenOnControllerProvider.future), isFalse);
    expect(await to.read(timeTargetsControllerProvider.future), hasLength(1));
  });

  test(
    'a group the bundle does not hold is left alone even if chosen',
    () async {
      final to = _device();
      await to.read(timeTargetsControllerProvider.notifier).addTarget(_future);
      final noData = await _bundleFrom(
        encodeBundle(
          read: (_) => null,
          now: DateTime(2026),
          groups: {TransferGroup.settings},
        ),
      );

      final result = await to
          .read(settingsTransferServiceProvider)
          .apply(noData, groups: TransferGroup.values.toSet());

      expect(result.ok, isTrue);
      expect(await to.read(timeTargetsControllerProvider.future), hasLength(1));
    },
  );

  test('running state is not touched by an import', () async {
    SharedPreferences.setMockInitialValues({
      'timer_state_json': '{"targetEpochMs":4102444800000,"mode":"normal"}',
      'completion_time_epoch_ms': 4102444800000,
    });
    final device = _device();
    final empty = await _bundleFrom(
      encodeBundle(
        read: (_) => null,
        now: DateTime(2026),
        groups: TransferGroup.values.toSet(),
      ),
    );

    await device
        .read(settingsTransferServiceProvider)
        .apply(empty, groups: TransferGroup.values.toSet());

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('timer_state_json'), isNotNull);
    expect(prefs.getInt('completion_time_epoch_ms'), 4102444800000);
  });

  test(
    'a write that fails stops the import and puts back what was there',
    () async {
      final store = _FlakyStore.empty();
      SharedPreferencesStorePlatform.instance = store;
      SharedPreferences.setMockInitialValues({});
      SharedPreferencesStorePlatform.instance = store;
      final device = _device();
      await device
          .read(keepScreenOnControllerProvider.notifier)
          .setEnabled(
            enabled: false,
          );
      await device
          .read(autoDimSettingsControllerProvider.notifier)
          .setDelaySeconds(
            90,
          );
      final prefs = await SharedPreferences.getInstance();
      final before = prefs.getString(autoDimSettingsJsonKey);

      // The bundle sets keep-screen-on back to true and auto-dim to its
      // defaults; the third write from here fails.
      final bundle = await _bundleFrom(
        '{"app":"session-timer","format":1,"settings":'
        '{"keep_screen_on":true,"auto_dim_settings_json":{"delaySeconds":15}}}',
      );
      store
        ..writes = 0
        ..failOn.add(2);
      final result = await device
          .read(settingsTransferServiceProvider)
          .apply(bundle, groups: {TransferGroup.settings});

      expect(result.ok, isFalse);
      expect(result.failed, isNotEmpty);
      expect(prefs.getBool(keepScreenOnKey), isFalse);
      expect(prefs.getString(autoDimSettingsJsonKey), before);
      expect(await device.read(keepScreenOnControllerProvider.future), isFalse);
    },
  );

  test('what belongs to a numbered panel arrives on another device', () async {
    final from = _device();
    await from.read(timerNamesControllerProvider.notifier).setName(2, '休憩');
    await from
        .read(panelLayoutsControllerProvider.notifier)
        .setLayout(PanelOrientation.portrait, _onlyTimer2);
    await from.read(minutesLaterControllerProvider.notifier).setMinutes(3, 45);
    final text = await from
        .read(settingsTransferServiceProvider)
        .export(groups: {TransferGroup.settings});

    SharedPreferences.setMockInitialValues({});
    final to = _device();
    await to
        .read(settingsTransferServiceProvider)
        .apply(await _bundleFrom(text), groups: {TransferGroup.settings});

    expect(await to.read(timerNamesControllerProvider.future), {2: '休憩'});
    final minutesLater = await to.read(minutesLaterControllerProvider.future);
    expect(minutesLater[3]!.minutes, 45);
    final layouts = await to.read(panelLayoutsControllerProvider.future);
    expect(layouts.portrait.sameAs(_onlyTimer2), isTrue);
  });

  test('a running timer survives an import that could not be saved', () async {
    final store = _FlakyStore.empty();
    SharedPreferencesStorePlatform.instance = store;
    final device = _device();
    final layouts = device.read(panelLayoutsControllerProvider.notifier);
    await layouts.setLayout(PanelOrientation.portrait, _onlyTimer2);
    final timing = device.read(timingControllerProvider.notifier);
    await timing.startTimer(2, TimerMode.normal, const Duration(hours: 1));
    bool isRunning() =>
        device.read(timingControllerProvider).value!.state.timer(2).isSet;
    expect(isRunning(), isTrue);
    final bundle = await _bundleFrom(
      '{"app":"session-timer","format":1,"settings":{"keep_screen_on":true}}',
    );
    await _warm(device);
    final service = device.read(settingsTransferServiceProvider);

    store
      ..writes = 0
      ..failOn.add(1);
    final failed = await service.apply(
      bundle,
      groups: {TransferGroup.settings},
    );
    expect(failed.ok, isFalse);
    expect(isRunning(), isTrue);

    store.failOn.clear();
    final saved = await service.apply(bundle, groups: {TransferGroup.settings});
    expect(saved.ok, isTrue);
    expect(isRunning(), isFalse);
  });

  test('a storage error is a failed write: stops and puts back', () async {
    final store = _FlakyStore.empty();
    SharedPreferencesStorePlatform.instance = store;
    final device = _device();
    await device
        .read(keepScreenOnControllerProvider.notifier)
        .setEnabled(
          enabled: false,
        );
    await device
        .read(timeTargetsControllerProvider.notifier)
        .addTarget(
          _future,
        );
    final prefs = await SharedPreferences.getInstance();
    final targetsBefore = prefs.getString('time_targets_json');

    final bundle = await _bundleFrom(
      '{"app":"session-timer","format":1,'
      '"settings":{"keep_screen_on":true},'
      '"data":{"time_targets_json":[]}}',
    );
    // keep_screen_on is written (1), then the next write throws (2).
    await _warm(device);
    store
      ..writes = 0
      ..throwOn.add(2);
    final result = await device
        .read(settingsTransferServiceProvider)
        .apply(bundle, groups: TransferGroup.values.toSet());

    expect(result.ok, isFalse);
    expect(result.notRestored, isEmpty);
    expect(prefs.getBool(keepScreenOnKey), isFalse);
    expect(prefs.getString('time_targets_json'), targetsBefore);
  });

  test('says what could not be put back', () async {
    final store = _FlakyStore.empty();
    SharedPreferencesStorePlatform.instance = store;
    final device = _device();
    await device
        .read(keepScreenOnControllerProvider.notifier)
        .setEnabled(
          enabled: false,
        );
    final bundle = await _bundleFrom(
      '{"app":"session-timer","format":1,'
      '"settings":{"keep_screen_on":true,"auto_dim_settings_json":{}}}',
    );
    // Write 1 (keep_screen_on) works, write 2 fails, and so does the
    // restore of keep_screen_on, which is write 3.
    await _warm(device);
    store
      ..writes = 0
      ..failOn.addAll([2, 3]);
    final result = await device
        .read(settingsTransferServiceProvider)
        .apply(bundle, groups: {TransferGroup.settings});

    expect(result.ok, isFalse);
    expect(result.notRestored, isNotEmpty);
  });

  test('stops at the first failed write', () async {
    final store = _FlakyStore.empty();
    SharedPreferencesStorePlatform.instance = store;
    final device = _device();
    await device
        .read(keepScreenOnControllerProvider.notifier)
        .setEnabled(
          enabled: false,
        );
    final bundle = await _bundleFrom(
      '{"app":"session-timer","format":1,'
      '"settings":{"keep_screen_on":true,"auto_dim_settings_json":{},'
      '"analog_clock_json":{}}}',
    );
    await _warm(device);
    store
      ..writes = 0
      ..failOn.add(1);
    await device
        .read(settingsTransferServiceProvider)
        .apply(bundle, groups: {TransferGroup.settings});

    // One failed write, then nothing more: no other key was touched.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('analog_clock_json'), isFalse);
  });

  test('a mutation already in flight cannot overwrite the import', () async {
    final store = _FlakyStore.empty();
    SharedPreferencesStorePlatform.instance = store;
    final device = _device();
    await device.read(timeTargetsControllerProvider.future);
    final bundle = await _bundleFrom(
      '{"app":"session-timer","format":1,"data":{"time_targets_json":[]}}',
    );

    // This write is still in flight when the import starts. If the import
    // wrote straight away, this one would land after it and win.
    store.delayNext = const Duration(milliseconds: 80);
    final pending = device
        .read(timeTargetsControllerProvider.notifier)
        .addTarget(_future);
    await pumpEventQueue();
    final result = await device
        .read(settingsTransferServiceProvider)
        .apply(bundle, groups: {TransferGroup.data});
    await pending;

    expect(result.ok, isTrue);
    expect(await device.read(timeTargetsControllerProvider.future), isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('time_targets_json'), '[]');
  });

  test(
    'a mutation queued during the import builds on the imported value',
    () async {
      final store = _FlakyStore.empty();
      SharedPreferencesStorePlatform.instance = store;
      final device = _device();
      // Let every data controller finish loading, so their own cleanup writes
      // don't use up the delay below.
      await Future.wait([
        device.read(timeTargetsControllerProvider.future),
        readEvents(device),
        device.read(sessionPlanControllerProvider.future),
      ]);
      final bundle = await _bundleFrom(
        '{"app":"session-timer","format":1,'
        '"data":{"time_targets_json":'
        '[{"id":"a","epochMs":4102444800000,"title":"取込"}]}}',
      );

      // The import's first write takes a while, so the import is certainly
      // still holding the queues when the mutation below is queued.
      store.delayNext = const Duration(milliseconds: 80);
      var importDone = false;
      final applying = device
          .read(settingsTransferServiceProvider)
          .apply(bundle, groups: {TransferGroup.data})
          .whenComplete(() => importDone = true);
      await pumpEventQueue();
      expect(importDone, isFalse, reason: 'the import must still be running');
      final later = device
          .read(timeTargetsControllerProvider.notifier)
          .addTarget(DateTime(2099, 6), title: '後から');
      await applying;
      await later;

      // Both survive: the import was not lost, and the later change did not
      // start from the value from before the import.
      final titles = (await device.read(timeTargetsControllerProvider.future))
          .map((t) => t.title)
          .toSet();
      expect(titles, containsAll(<String?>['取込', '後から']));
    },
  );
}
