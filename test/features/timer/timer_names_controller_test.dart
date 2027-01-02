import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/timer/timer_names_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

ProviderContainer _container() {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('a timer without a name goes by its number', () {
    expect(timerTitle(null, 2), 'タイマー2');
    expect(timerTitle(const {1: '休憩'}, 2), 'タイマー2');
    expect(timerTitle(const {2: '休憩'}, 2), '休憩');
  });

  test('names are kept by number and read back', () async {
    SharedPreferences.setMockInitialValues({});
    final names = _container().read(timerNamesControllerProvider.notifier);
    await names.setName(1, ' 休憩\n時間 ');
    await names.setName(3, '発表');

    expect(
      await _container().read(timerNamesControllerProvider.future),
      {1: '休憩 時間', 3: '発表'},
    );
  });

  test('a blank name goes back to the number', () async {
    SharedPreferences.setMockInitialValues({timerNamesJsonKey: '{"2":"休憩"}'});
    final container = _container();
    await container
        .read(timerNamesControllerProvider.notifier)
        .setName(2, '  ');

    expect(container.read(timerNamesControllerProvider).value, isEmpty);
  });

  test('a long name is cut without splitting a character', () async {
    SharedPreferences.setMockInitialValues({});
    final container = _container();
    await container
        .read(timerNamesControllerProvider.notifier)
        .setName(1, '👨‍👩‍👧' * (maxTimerNameLength + 5));

    expect(
      container.read(timerNamesControllerProvider).value,
      {1: '👨‍👩‍👧' * maxTimerNameLength},
    );
  });

  test('unusable stored names are ignored', () async {
    for (final stored in ['not json', '[]', '{"4":"x","1":5,"2":""}']) {
      SharedPreferences.setMockInitialValues({timerNamesJsonKey: stored});
      expect(
        await _container().read(timerNamesControllerProvider.future),
        isEmpty,
        reason: stored,
      );
    }
  });
}
