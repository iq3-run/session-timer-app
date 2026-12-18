import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/keep_screen_on/keep_screen_on_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _FlakyStore extends InMemorySharedPreferencesStore {
  _FlakyStore.empty() : super.empty();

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

ProviderContainer _container() {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('KeepScreenOnController', () {
    test('defaults to ON when nothing is stored', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _container();

      expect(
        await container.read(keepScreenOnControllerProvider.future),
        isTrue,
      );
    });

    test('reads a stored OFF value', () async {
      SharedPreferences.setMockInitialValues({keepScreenOnKey: false});
      final container = _container();

      expect(
        await container.read(keepScreenOnControllerProvider.future),
        isFalse,
      );
    });

    test('a non-bool stored value falls back to the default', () async {
      SharedPreferences.setMockInitialValues({keepScreenOnKey: 'garbage'});
      final container = _container();

      expect(
        await container.read(keepScreenOnControllerProvider.future),
        isTrue,
      );
    });

    test('setEnabled updates the state and persists it', () async {
      SharedPreferences.setMockInitialValues({});
      final container = _container();
      await container.read(keepScreenOnControllerProvider.future);

      await container
          .read(keepScreenOnControllerProvider.notifier)
          .setEnabled(enabled: false);

      expect(container.read(keepScreenOnControllerProvider).value, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(keepScreenOnKey), isFalse);
    });

    test('a failed write surfaces an error and stores nothing', () async {
      final store = _FlakyStore.empty();
      SharedPreferencesStorePlatform.instance = store;
      SharedPreferences.resetStatic();
      final container = _container();
      await container.read(keepScreenOnControllerProvider.future);

      store.failNextWrite = true;
      await container
          .read(keepScreenOnControllerProvider.notifier)
          .setEnabled(enabled: false);

      expect(container.read(keepScreenOnControllerProvider).hasError, isTrue);
      // The plugin's own in-memory cache is updated before the platform
      // write, so check what the store itself received.
      final stored = await store.getAll();
      expect(stored.containsKey('flutter.$keepScreenOnKey'), isFalse);
    });
  });
}
