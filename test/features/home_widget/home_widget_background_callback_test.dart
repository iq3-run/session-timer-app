import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/core/timing/preferences_timing_store.dart';
import 'package:session_timer/core/timing/timing_operations.dart';
import 'package:session_timer/core/timing/timing_state.dart';
import 'package:session_timer/features/home_widget/home_widget_background_callback.dart';
import 'package:session_timer/features/home_widget/home_widget_sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timing_store/timing_store.dart';

import 'fake_home_widget_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeHomeWidgetChannel channel;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    channel = FakeHomeWidgetChannel()..install();
  });

  tearDown(() => channel.uninstall());

  test('applies what was recorded, then redraws the timing widgets', () async {
    final store = PreferencesTimingStore(
      () => DateTime.now().millisecondsSinceEpoch,
    );
    await store.append(stopwatchOperation(StopwatchAction.start));

    await homeWidgetBackgroundCallback(
      Uri.parse('homewidget://stopwatch/start'),
    );

    final document = (await store.snapshot() as StoreReady).document;
    expect(document['inbox'], isEmpty);
    final state = TimingState.fromJson(
      document['state']! as Map<String, Object?>,
    );
    expect(state.stopwatch.isRunning, isTrue);
    expect(channel.updatedAndroidNames, [
      stopwatchWidgetAndroidName,
      timerWidgetAndroidName,
      timerControlWidgetAndroidName,
    ]);
  });

  // The Kotlin side checks that its buttons record this sample.
  test('every operation a widget button records can be applied', () {
    final sample = jsonDecode(
      File(
        'packages/timing_store/test_data/widget_operations.json',
      ).readAsStringSync(),
    ) as List<Object?>;

    for (final entry in sample.cast<Map<String, Object?>>()) {
      final record = {...entry, 'version': 1, 't': 1000};

      expect(
        () => applyOperation(const TimingState(), record),
        returnsNormally,
        reason: '${entry['button']}',
      );
    }
  });
}
