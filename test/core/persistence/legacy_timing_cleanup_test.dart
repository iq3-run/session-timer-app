import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/core/persistence/legacy_timing_cleanup.dart';
import 'package:session_timer/features/home_widget/home_widget_gateway.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingGateway implements HomeWidgetGateway {
  _RecordingGateway({this.failure});

  final Exception? failure;
  final saved = <String, Object?>{};

  @override
  Future<void> saveWidgetData(String key, Object? value) async {
    if (failure case final error?) throw error;
    saved[key] = value;
  }

  @override
  Future<void> updateWidget({required String androidName}) async {}

  @override
  Future<String?> getWidgetData(String key) async => null;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'stopwatch_state_json': '{"accumulatedMs":5}',
      'timer_state_json': '{"targetEpochMs":1}',
      'completion_time_epoch_ms': 10,
    });
  });

  test('removes the old timing state and keeps everything else', () async {
    final widgets = _RecordingGateway();

    await removeLegacyTimingState(widgets);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'completion_time_epoch_ms'});
    expect(widgets.saved, {
      'stopwatch_accumulated_ms': null,
      'stopwatch_running_since_epoch_ms': null,
      'timer_target_epoch_ms': null,
    });
  });

  test('still removes the app keys when the widgets are unavailable', () async {
    final widgets = _RecordingGateway(
      failure: MissingPluginException('no widgets'),
    );

    await expectLater(removeLegacyTimingState(widgets), completes);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'completion_time_epoch_ms'});
  });
}
