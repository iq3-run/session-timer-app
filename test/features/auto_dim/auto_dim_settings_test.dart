import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/auto_dim/auto_dim_settings.dart';
import 'package:session_timer/features/auto_dim/auto_dim_settings_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

ProviderContainer _container() {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('AutoDimSettings', () {
    test('defaults: off, 15 s to dim, 5 s lead', () {
      const s = AutoDimSettings();
      expect(s.enabled, isFalse);
      expect(s.delaySeconds, 15);
      expect(s.leadSeconds, 5);
    });

    test('fromJson keeps valid values', () {
      final s = AutoDimSettings.fromJson({
        'enabled': true,
        'delaySeconds': 30,
        'leadSeconds': 8,
      });
      expect(s.enabled, isTrue);
      expect(s.delaySeconds, 30);
      expect(s.leadSeconds, 8);
    });

    test('fromJson replaces only the bad fields with defaults', () {
      final s = AutoDimSettings.fromJson({
        'enabled': true,
        'delaySeconds': 'x',
        'leadSeconds': 100000,
      });
      expect(s.enabled, isTrue);
      expect(s.delaySeconds, defaultAutoDimDelaySeconds);
      expect(s.leadSeconds, defaultAutoDimLeadSeconds);
    });
  });

  group('AutoDimSettingsController', () {
    test('is the defaults when nothing is stored', () async {
      SharedPreferences.setMockInitialValues({});
      final s = await _container().read(
        autoDimSettingsControllerProvider.future,
      );
      expect(s.enabled, isFalse);
      expect(s.delaySeconds, 15);
    });

    test('corrupt stored data degrades to the defaults', () async {
      SharedPreferences.setMockInitialValues({autoDimSettingsJsonKey: '{oops'});
      final s = await _container().read(
        autoDimSettingsControllerProvider.future,
      );
      expect(s.enabled, isFalse);
    });

    test('changes are applied and persisted', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _container();
      await container.read(autoDimSettingsControllerProvider.future);
      final controller = container.read(
        autoDimSettingsControllerProvider.notifier,
      );

      await controller.setEnabled(enabled: true);
      await controller.setDelaySeconds(40);
      await controller.setLeadSeconds(12);

      final s = container.read(autoDimSettingsControllerProvider).value!;
      expect((s.enabled, s.delaySeconds, s.leadSeconds), (true, 40, 12));
      final prefs = await SharedPreferences.getInstance();
      final stored = jsonDecode(
        prefs.getString(autoDimSettingsJsonKey)!,
      ) as Map<String, dynamic>;
      expect(stored, {'enabled': true, 'delaySeconds': 40, 'leadSeconds': 12});
    });

    test('out-of-range seconds are ignored', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _container();
      await container.read(autoDimSettingsControllerProvider.future);
      final controller = container.read(
        autoDimSettingsControllerProvider.notifier,
      );

      await controller.setDelaySeconds(0);
      await controller.setLeadSeconds(-1);
      await controller.setDelaySeconds(maxAutoDimDelaySeconds + 1);

      final s = container.read(autoDimSettingsControllerProvider).value!;
      expect(s.delaySeconds, defaultAutoDimDelaySeconds);
      expect(s.leadSeconds, defaultAutoDimLeadSeconds);
    });
  });
}
