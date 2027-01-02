import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/timer/timer_label.dart';
import 'package:session_timer/features/timer/timer_state.dart';

void main() {
  group('timerLabel', () {
    final now = DateTime(2026, 8, 8, 20);

    test('returns the plain label when unset', () {
      expect(
        timerLabel('タイマー2', null, now, clockOffset: Duration.zero),
        'タイマー2',
      );
      expect(
        timerLabel(
          'タイマー2',
          const TimerState(),
          now,
          clockOffset: Duration.zero,
        ),
        'タイマー2',
      );
    });

    test('appends the end time while running (normal mode)', () {
      final target = now.add(const Duration(hours: 1, minutes: 45));
      final state = TimerState(targetEpochMs: target.millisecondsSinceEpoch);

      expect(
        timerLabel('タイマー2', state, now, clockOffset: Duration.zero),
        'タイマー2(21:45まで)',
      );
    });

    test('uses the linked-mode label while running (linked mode)', () {
      final target = now.add(const Duration(hours: 1, minutes: 45));
      final state = TimerState(
        targetEpochMs: target.millisecondsSinceEpoch,
        mode: TimerMode.linked,
      );

      expect(
        timerLabel('タイマー2', state, now, clockOffset: Duration.zero),
        'タイマー2・連動(21:45まで)',
      );
    });

    test('gives the end on the clock shown in the app', () {
      final target = now.add(const Duration(hours: 1, minutes: 45));
      final state = TimerState(targetEpochMs: target.millisecondsSinceEpoch);

      expect(
        timerLabel(
          'タイマー2',
          state,
          now,
          clockOffset: const Duration(minutes: -10),
        ),
        'タイマー2(21:35まで)',
      );
    });

    test('inserts （超過） before the end time once overdue', () {
      final target = now.subtract(const Duration(minutes: 5));
      final state = TimerState(targetEpochMs: target.millisecondsSinceEpoch);

      expect(
        timerLabel('タイマー2', state, now, clockOffset: Duration.zero),
        'タイマー2（超過）(19:55まで)',
      );
    });

    test('inserts （超過） for linked mode too', () {
      final target = now.subtract(const Duration(minutes: 5));
      final state = TimerState(
        targetEpochMs: target.millisecondsSinceEpoch,
        mode: TimerMode.linked,
      );

      expect(
        timerLabel('タイマー2', state, now, clockOffset: Duration.zero),
        'タイマー2・連動（超過）(19:55まで)',
      );
    });
  });
}
