import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/auto_dim/auto_dim_settings_controller.dart';
import 'package:session_timer/features/keep_screen_on/keep_screen_on_controller.dart';
import 'package:session_timer/features/schedule/session_event.dart';
import 'package:session_timer/features/schedule/session_event_controller.dart';
import 'package:session_timer/features/settings_transfer/settings_bundle.dart';
import 'package:session_timer/features/settings_transfer/settings_transfer_service.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// Fails the writes numbered in [failOn] (1-based), like a full disk.
class _FlakyStore extends InMemorySharedPreferencesStore {
  _FlakyStore.empty() : super.empty();

  final failOn = <int>{};
  final throwOn = <int>{};
  int writes = 0;

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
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

Future<SettingsBundle> _bundleFrom(String text) async {
  final result = parseBundle(text);
  expect(result.error, isNull);
  return result.bundle!;
}

final _future = DateTime(2099, 5, 1, 9);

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
    expect(await to.read(sessionEventControllerProvider.future), hasLength(1));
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
}
