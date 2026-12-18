import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/core/persistence/mutation_queue_notifier.dart';
import 'package:shared_preferences/shared_preferences.dart';

const keepScreenOnKey = 'keep_screen_on';

/// Whether the screen stays on while the app is open. ON unless the user
/// turned it off: a session timer is meant to be glanced at without
/// touching the device.
const defaultKeepScreenOn = true;

final keepScreenOnControllerProvider =
    AsyncNotifierProvider<KeepScreenOnController, bool>(
      KeepScreenOnController.new,
    );

/// The persisted "アプリ起動中は画面を消灯しない" setting. Applying it to the
/// device is `KeepScreenOnScheduler`'s job; this only owns the stored value.
class KeepScreenOnController extends MutationQueueNotifier<bool> {
  @override
  @protected
  bool get initialValue => defaultKeepScreenOn;

  @override
  @protected
  String get persistenceFailureMessage =>
      'SharedPreferences reported failure to persist $keepScreenOnKey';

  /// A missing or non-bool stored value falls back to the default rather
  /// than throwing, so corrupt data can't leave the setting unreadable.
  @override
  @protected
  Future<bool> loadInitial(SharedPreferences prefs) async {
    final stored = prefs.get(keepScreenOnKey);
    return stored is bool ? stored : defaultKeepScreenOn;
  }

  Future<void> setEnabled({required bool enabled}) => mutate((_) => enabled);

  @override
  @protected
  Future<bool> persist(SharedPreferences prefs, bool value) =>
      prefs.setBool(keepScreenOnKey, value);
}
