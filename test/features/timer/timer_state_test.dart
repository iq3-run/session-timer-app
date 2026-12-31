import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/timer/timer_state.dart';

void main() {
  group('TimerState', () {
    test('is not running when unset', () {
      const state = TimerState();

      expect(state.isRunning, isFalse);
      expect(state.targetTime, isNull);
    });

    test('isOverdueAt is false before the target and true at/after it', () {
      final target = DateTime(2026, 1, 1, 12);
      final state = TimerState(targetEpochMs: target.millisecondsSinceEpoch);

      expect(
        state.isOverdueAt(target.subtract(const Duration(seconds: 1))),
        isFalse,
      );
      expect(state.isOverdueAt(target), isTrue);
      expect(state.isOverdueAt(target.add(const Duration(seconds: 1))), isTrue);
    });

    test('remainingAt is positive before the target, negative after', () {
      final target = DateTime(2026, 1, 1, 12);
      final state = TimerState(targetEpochMs: target.millisecondsSinceEpoch);

      expect(
        state.remainingAt(target.subtract(const Duration(seconds: 30))),
        const Duration(seconds: 30),
      );
      expect(
        state.remainingAt(target.add(const Duration(seconds: 30))),
        const Duration(seconds: -30),
      );
    });
  });
}
