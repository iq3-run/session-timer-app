import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/minutes_later/minutes_later_controller.dart';
import 'package:session_timer/features/panels/panel_edit_mode.dart';
import 'package:session_timer/features/panels/panel_edit_toolbar.dart';
import 'package:session_timer/features/panels/panel_grid.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:session_timer/features/timer/timer_names_controller.dart';
import 'package:session_timer/features/timer/timer_state.dart';
import 'package:session_timer/features/timing/timing_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import '../../support/timing.dart';

class _Editing extends PanelEditMode {
  @override
  bool build() => true;
}

/// Fails to save the layouts, and nothing else.
class _FailingStore extends InMemorySharedPreferencesStore {
  _FailingStore(super.data) : super.withData();

  @override
  Future<bool> setValue(String valueType, String key, Object value) =>
      key.endsWith(panelLayoutsJsonKey)
      ? Future.value(false)
      : super.setValue(valueType, key, value);
}

PanelPlacement _timer(int id, int number, int col) => PanelPlacement(
  id: id,
  kind: PanelKind.timer,
  col: col,
  row: 0,
  colSpan: 2,
  rowSpan: 3,
  number: number,
);

PanelLayout _layout(List<int> numbers) => PanelLayout(
  columns: 8,
  rows: 20,
  placements: [
    for (final (i, number) in numbers.indexed) _timer(i + 1, number, i * 2),
  ],
);

final _running = TimerState(
  targetEpochMs: DateTime.now()
      .add(const Duration(hours: 1))
      .millisecondsSinceEpoch,
);

Future<void> _pump(
  WidgetTester tester, {
  required List<int> portrait,
  required List<int> landscape,
  required Map<int, TimerState> timers,
  bool failSaves = false,
}) async {
  final values = <String, Object>{
    ...timingPrefs(others: timers),
    timerNamesJsonKey: '{"2":"休憩"}',
    panelLayoutsJsonKey: jsonEncode({
      'version': panelLayoutsVersion,
      'portrait': _layout(portrait).toJson(),
      'landscape': _layout(landscape).toJson(),
    }),
  };
  SharedPreferences.setMockInitialValues(values);
  if (failSaves) {
    SharedPreferencesStorePlatform.instance = _FailingStore({
      for (final MapEntry(:key, :value) in values.entries)
        'flutter.$key': value,
    });
  }
  tester.view
    ..physicalSize = const Size(800, 1000)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [panelEditModeProvider.overrideWith(_Editing.new)],
      child: const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              PanelEditToolbar(),
              Expanded(child: PanelGrid()),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(PanelGrid)));

bool _isRunning(WidgetTester tester, int number) => _container(
  tester,
).read(timingControllerProvider).value!.state.timer(number).isSet;

List<int> _numbers(WidgetTester tester) => [
  for (final p in _container(
    tester,
  ).read(panelLayoutsControllerProvider).value!.portrait.placements)
    if (p.kind == PanelKind.timer) p.number,
];

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Future<void> _delete(WidgetTester tester, int id) async {
  await tester.tap(find.byKey(ValueKey('panelFrame_$id')));
  await tester.pumpAndSettle();
  await _tap(tester, 'panelDeleteButton');
}

final Finder _confirm = find.byKey(const Key('stopTimersConfirmButton'));

void main() {
  testWidgets('deleting the last panel of a running timer asks, then stops '
      'that timer alone', (tester) async {
    await _pump(
      tester,
      portrait: [1, 2],
      landscape: [1],
      timers: {1: _running, 2: _running},
    );

    await _delete(tester, 2);
    expect(_confirm, findsOneWidget);
    expect(find.textContaining('「休憩」'), findsOneWidget);
    expect(_numbers(tester), [1, 2]);

    await _tap(tester, 'stopTimersConfirmButton');
    expect(_numbers(tester), [1]);
    expect(_isRunning(tester, 2), isFalse);
    expect(_isRunning(tester, 1), isTrue);
  });

  testWidgets('turning the screen while it asks does not lose the answer', (
    tester,
  ) async {
    await _pump(
      tester,
      portrait: [1, 2],
      landscape: [1, 3],
      timers: {2: _running},
    );

    await _delete(tester, 2);
    tester.view.physicalSize = const Size(1000, 800);
    await tester.pumpAndSettle();
    await _tap(tester, 'stopTimersConfirmButton');

    expect(_numbers(tester), [1]);
    expect(_isRunning(tester, 2), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('deciding against it changes nothing', (tester) async {
    await _pump(
      tester,
      portrait: [1, 2],
      landscape: [1],
      timers: {2: _running},
    );

    await _delete(tester, 2);
    await _tap(tester, 'stopTimersCancelButton');

    expect(_numbers(tester), [1, 2]);
    expect(_isRunning(tester, 2), isTrue);
    // Still selected, to be tried again or moved.
    expect(find.byKey(const Key('panelDeleteButton')), findsOneWidget);
  });

  testWidgets('a timer the other orientation still shows keeps running', (
    tester,
  ) async {
    await _pump(
      tester,
      portrait: [1, 2],
      landscape: [2],
      timers: {2: _running},
    );

    await _delete(tester, 2);

    expect(_confirm, findsNothing);
    expect(_numbers(tester), [1]);
    expect(_isRunning(tester, 2), isTrue);
  });

  testWidgets('a timer that is not running is deleted without asking', (
    tester,
  ) async {
    await _pump(tester, portrait: [1, 2], landscape: [1], timers: {});

    await _delete(tester, 2);

    expect(_confirm, findsNothing);
    expect(_numbers(tester), [1]);
  });

  testWidgets('the timer keeps running when the layout cannot be saved', (
    tester,
  ) async {
    await _pump(
      tester,
      portrait: [1, 2],
      landscape: [1],
      timers: {2: _running},
      failSaves: true,
    );

    await _delete(tester, 2);
    await _tap(tester, 'stopTimersConfirmButton');

    expect(_numbers(tester), [1, 2]);
    expect(_isRunning(tester, 2), isTrue);
  });

  testWidgets('a preset asks too, and stops what it leaves out', (
    tester,
  ) async {
    await _pump(
      tester,
      portrait: [1, 2, 3],
      landscape: [1, 3],
      timers: {1: _running, 2: _running, 3: _running},
    );

    await _tap(tester, 'panelPresetButton');
    await _tap(tester, 'panelPresetStandard');
    expect(_confirm, findsOneWidget);
    await _tap(tester, 'stopTimersConfirmButton');

    expect(_numbers(tester), [1]);
    expect(
      [
        for (final n in [1, 2, 3]) _isRunning(tester, n),
      ],
      [true, false, true],
    );
  });

  testWidgets('a fourth timer cannot be chosen', (tester) async {
    await _pump(tester, portrait: [1, 2, 3], landscape: [1], timers: {});

    await _tap(tester, 'panelAddButton');

    expect(find.text('置けるのは3枚までです'), findsOneWidget);
    await _tap(tester, 'panelAddOption_timer');
    expect(_numbers(tester), [1, 2, 3]);
    expect(find.text('置けるのは3枚までです'), findsOneWidget);
  });

  testWidgets('the gear names a timer, and a deleted one keeps its name', (
    tester,
  ) async {
    await _pump(tester, portrait: [1, 2], landscape: [1], timers: {});

    await tester.tap(find.byKey(const ValueKey('panelFrame_2')));
    await tester.pumpAndSettle();
    await _tap(tester, 'panelSettingsButton');
    expect(find.text('タイマー2の名前'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('timerNameField')), '発表');
    await _tap(tester, 'timerNameSaveButton');
    // On the panel and on its frame.
    expect(find.text('発表'), findsNWidgets(2));

    await _tap(tester, 'panelDeleteButton');
    expect(find.text('発表'), findsNothing);
    await _tap(tester, 'panelAddButton');
    await _tap(tester, 'panelAddOption_timer');
    expect(_numbers(tester), [1, 2]);
    expect(find.text('発表'), findsNWidgets(2));
  });

  testWidgets('a deleted ○分後 panel comes back as it was, and a fourth cannot '
      'be chosen', (tester) async {
    await _pump(tester, portrait: [1], landscape: [1], timers: {});
    for (var i = 0; i < 3; i++) {
      await _tap(tester, 'panelAddButton');
      await _tap(tester, 'panelAddOption_minutesLater');
    }
    List<int> numbers() => [
      for (final p in _container(
        tester,
      ).read(panelLayoutsControllerProvider).value!.portrait.placements)
        if (p.kind == PanelKind.minutesLater) p.number,
    ];
    expect(numbers(), [1, 2, 3]);
    await _container(
      tester,
    ).read(minutesLaterControllerProvider.notifier).setMinutes(2, 45);
    await tester.pumpAndSettle();
    expect(find.text('45分後の時刻'), findsOneWidget);

    await _tap(tester, 'panelAddButton');
    await _tap(tester, 'panelAddOption_minutesLater');
    expect(find.text('置けるのは3枚までです'), findsOneWidget);
    expect(numbers(), [1, 2, 3]);
    Navigator.of(tester.element(find.text('置けるのは3枚までです'))).pop();
    await tester.pumpAndSettle();

    await _delete(tester, 3);
    expect(numbers(), [1, 3]);
    expect(find.text('45分後の時刻'), findsNothing);
    await _tap(tester, 'panelAddButton');
    await _tap(tester, 'panelAddOption_minutesLater');
    expect(numbers(), [1, 3, 2]);
    expect(find.text('45分後の時刻'), findsOneWidget);
  });
}
