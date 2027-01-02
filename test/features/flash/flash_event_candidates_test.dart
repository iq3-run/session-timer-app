import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/flash/flash_event.dart';
import 'package:session_timer/features/flash/flash_event_candidates.dart';
import 'package:session_timer/features/timer/timer_state.dart';
import 'package:session_timer/features/timing/timing_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/timing.dart';

void main() {
  test('holds the flashes of every timer', () async {
    SharedPreferences.setMockInitialValues({});
    final timer = TimerState(
      targetEpochMs: DateTime(2099).millisecondsSinceEpoch,
    );
    final container = ProviderContainer(
      overrides: fixedTiming(timer, others: {2: timer, 3: timer}),
    );
    addTearDown(container.dispose);
    await container.read(timingControllerProvider.future);

    expect(
      container.read(flashEventCandidatesProvider).map((e) => e.id),
      [
        for (final number in [1, 2, 3])
          ...timerFlashEvents(
            timer,
            number: number,
            title: '',
          ).map((e) => e.id),
      ],
    );
  });
}
