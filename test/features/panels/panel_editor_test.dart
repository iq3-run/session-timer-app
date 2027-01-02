import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/panels/panel_edit_mode.dart';
import 'package:session_timer/features/panels/panel_editor.dart';
import 'package:session_timer/features/panels/panel_grid.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _FailingStore extends InMemorySharedPreferencesStore {
  _FailingStore(super.data) : super.withData();

  bool failWrites = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) =>
      failWrites ? Future.value(false) : super.setValue(valueType, key, value);
}

class _Editing extends PanelEditMode {
  @override
  bool build() => true;
}

PanelPlacement _p(
  int id,
  PanelKind kind,
  int col,
  int row,
  int colSpan,
  int rowSpan,
) => PanelPlacement(
  id: id,
  kind: kind,
  col: col,
  row: row,
  colSpan: colSpan,
  rowSpan: rowSpan,
);

/// 4 × 8 cells over 400 × 800 → 100 × 100 cells.
PanelLayout _two() => PanelLayout(
  columns: 4,
  rows: 8,
  placements: [
    _p(1, PanelKind.clock, 0, 0, 2, 2),
    _p(2, PanelKind.timer, 2, 0, 2, 2),
  ],
);

int _taps = 0;

Future<void> _pump(
  WidgetTester tester,
  PanelLayout layout, {
  bool editing = true,
}) async {
  _taps = 0;
  SharedPreferences.setMockInitialValues({
    panelLayoutsJsonKey: jsonEncode({
      'version': 1,
      'portrait': layout.toJson(),
      'landscape': layout.toJson(),
    }),
  });
  tester.view
    ..physicalSize = const Size(400, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (editing) panelEditModeProvider.overrideWith(_Editing.new),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 800,
            child: PanelGrid(
              panelBuilder: (p) => GestureDetector(
                onTap: () => _taps++,
                child: Text(p.kind.id),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<List<PanelPlacement>> _saved() async {
  final prefs = await SharedPreferences.getInstance();
  final json = jsonDecode(prefs.getString(panelLayoutsJsonKey)!) as Map;
  return PanelLayout.tryFromJson(
    json['portrait'] as Map<String, dynamic>,
  )!.placements;
}

PanelPlacement _by(List<PanelPlacement> l, int id) =>
    l.firstWhere((p) => p.id == id);

/// Drags from [from] by [by] in small steps, so the editor sees every cell
/// on the way.
Future<void> _drag(WidgetTester tester, Offset from, Offset by) async {
  final gesture = await tester.startGesture(from);
  const steps = 10;
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(by / steps.toDouble());
    await tester.pump();
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

Finder _frame(int id) => find.byKey(ValueKey('panelFrame_$id'));

void main() {
  testWidgets('the frame says which of its kind a numbered panel is', (
    tester,
  ) async {
    await _pump(
      tester,
      PanelLayout(
        columns: 4,
        rows: 8,
        placements: [
          _p(1, PanelKind.clock, 0, 0, 2, 2),
          _p(2, PanelKind.minutesLater, 0, 2, 4, 2),
          _p(3, PanelKind.minutesLater, 0, 4, 4, 2).copyWith(number: 3),
        ],
      ),
    );

    expect(find.text('現在時刻'), findsOneWidget);
    expect(find.text('○分後の時刻（1）'), findsOneWidget);
    expect(find.text('○分後の時刻（3）'), findsOneWidget);
  });

  testWidgets('outside editing there are no frames and panels are live', (
    tester,
  ) async {
    await _pump(tester, _two(), editing: false);

    expect(_frame(1), findsNothing);
    await tester.tap(find.text('clock'));
    expect(_taps, 1);
  });

  testWidgets('editing shows a labelled frame and mutes the panels', (
    tester,
  ) async {
    await _pump(tester, _two());

    expect(_frame(1), findsOneWidget);
    expect(_frame(2), findsOneWidget);
    expect(find.text('現在時刻'), findsOneWidget);
    expect(find.text('タイマー1'), findsOneWidget);

    await tester.tapAt(const Offset(100, 100));
    expect(_taps, 0);
  });

  testWidgets('tapping a frame selects it; tapping outside clears it', (
    tester,
  ) async {
    await _pump(tester, _two());
    expect(find.byKey(const Key('panelDeleteButton')), findsNothing);

    await tester.tap(_frame(1));
    await tester.pump();
    expect(find.byKey(const Key('panelDeleteButton')), findsOneWidget);
    expect(find.byKey(const Key('panelResizeHandle')), findsOneWidget);
    // The clock has no settings of its own.
    expect(find.byKey(const Key('panelSettingsButton')), findsNothing);

    await tester.tapAt(const Offset(200, 600));
    await tester.pump();
    expect(find.byKey(const Key('panelDeleteButton')), findsNothing);
  });

  testWidgets('dragging a panel moves it by whole cells and saves', (
    tester,
  ) async {
    await _pump(tester, _two());

    await _drag(tester, const Offset(100, 100), const Offset(0, 330));

    final saved = await _saved();
    expect(_by(saved, 1).col, 0);
    expect(_by(saved, 1).row, 3);
    expect(_by(saved, 2).row, 0);
    expect(
      tester.getRect(find.byKey(const ValueKey('panel_1'))).top,
      closeTo(300, 0.01),
    );
  });

  testWidgets('a drag past the last spot that fits stops there', (
    tester,
  ) async {
    final layout = PanelLayout(
      columns: 4,
      rows: 8,
      placements: [
        _p(1, PanelKind.clock, 0, 0, 1, 1),
        _p(2, PanelKind.timer, 3, 0, 1, 1),
      ],
    );
    await _pump(tester, layout);

    await _drag(tester, const Offset(50, 50), const Offset(380, 0));

    expect(_by(await _saved(), 1).col, 2);
  });

  testWidgets('a move that fits nowhere leaves the panel where it was', (
    tester,
  ) async {
    await _pump(tester, _two());

    // Straight into the neighbour, looked at before the finger lifts.
    final gesture = await tester.startGesture(const Offset(100, 100));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(13, 0));
      await tester.pump();
    }
    expect(
      tester.getRect(find.byKey(const ValueKey('panel_1'))).left,
      closeTo(0, 0.01),
    );
    await gesture.up();
    await tester.pumpAndSettle();

    expect(_by(await _saved(), 1).col, 0);
  });

  testWidgets('a panel cannot be dragged out of the grid', (tester) async {
    await _pump(tester, _two());

    final gesture = await tester.startGesture(const Offset(100, 100));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(-40, -40));
      await tester.pump();
    }
    final rect = tester.getRect(find.byKey(const ValueKey('panel_1')));
    expect(rect.left, closeTo(0, 0.01));
    expect(rect.top, closeTo(0, 0.01));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('the bottom-right handle resizes the selected panel', (
    tester,
  ) async {
    await _pump(tester, _two());
    await tester.tap(_frame(1));
    await tester.pump();

    final handle = tester.getCenter(
      find.byKey(const Key('panelResizeHandle')),
    );
    await _drag(tester, handle, const Offset(0, 230));

    final saved = await _saved();
    expect(_by(saved, 1).rowSpan, 4);
    expect(_by(saved, 1).colSpan, 2);
    expect(_by(saved, 1).row, 0);
  });

  testWidgets('a panel cannot be resized below one cell', (tester) async {
    await _pump(tester, _two());
    await tester.tap(_frame(1));
    await tester.pump();

    final handle = tester.getCenter(
      find.byKey(const Key('panelResizeHandle')),
    );
    await _drag(tester, handle, const Offset(-380, -380));

    final saved = await _saved();
    expect(_by(saved, 1).colSpan, 1);
    expect(_by(saved, 1).rowSpan, 1);
  });

  testWidgets('the delete button removes the selected panel', (tester) async {
    await _pump(tester, _two());
    await tester.tap(_frame(2));
    await tester.pump();

    await tester.tap(find.byKey(const Key('panelDeleteButton')));
    await tester.pumpAndSettle();

    expect((await _saved()).map((p) => p.id), [1]);
    expect(_frame(2), findsNothing);
    expect(find.byKey(const Key('panelDeleteButton')), findsNothing);
  });

  testWidgets('the last panel cannot be deleted', (tester) async {
    final layout = PanelLayout(
      columns: 4,
      rows: 8,
      placements: [_p(1, PanelKind.clock, 0, 0, 2, 2)],
    );
    await _pump(tester, layout);
    await tester.tap(_frame(1));
    await tester.pump();

    await tester.tap(find.byKey(const Key('panelDeleteButton')));
    await tester.pump();

    expect(find.text('最後の 1 枚は削除できません'), findsOneWidget);
    expect((await _saved()).map((p) => p.id), [1]);
  });

  testWidgets('the analog clock panel has a settings gear', (tester) async {
    final layout = PanelLayout(
      columns: 4,
      rows: 8,
      placements: [
        _p(1, PanelKind.clock, 0, 0, 2, 2),
        _p(2, PanelKind.analogClock, 0, 2, 4, 4),
      ],
    );
    await _pump(tester, layout);

    await tester.tap(_frame(2));
    await tester.pump();
    expect(find.byKey(const Key('panelSettingsButton')), findsOneWidget);

    await tester.tap(find.byKey(const Key('panelSettingsButton')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('closeAnalogClockSettingsButton')),
      findsOneWidget,
    );
  });

  testWidgets('a selection does not carry over to another panel', (
    tester,
  ) async {
    await _pump(tester, _two());
    await tester.tap(_frame(2));
    await tester.pump();
    expect(find.byKey(const Key('panelDeleteButton')), findsOneWidget);

    // Panel 2 goes away (here: deleted elsewhere in the layout).
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PanelGrid)),
    );
    await container
        .read(panelLayoutsControllerProvider.notifier)
        .setLayout(
          PanelOrientation.portrait,
          PanelLayout(
            columns: 4,
            rows: 8,
            placements: [_p(1, PanelKind.clock, 0, 0, 2, 2)],
          ),
        );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('panelDeleteButton')), findsNothing);

    // The id comes back on another panel: it must not start out selected.
    await container
        .read(panelLayoutsControllerProvider.notifier)
        .setLayout(PanelOrientation.portrait, _two());
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('panelDeleteButton')), findsNothing);
  });

  testWidgets('rotating clears the selection and edits the other layout', (
    tester,
  ) async {
    await _pump(tester, _two());
    await tester.tap(_frame(1));
    await tester.pump();
    expect(find.byKey(const Key('panelDeleteButton')), findsOneWidget);

    tester.view.physicalSize = const Size(800, 400);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('panelDeleteButton')), findsNothing);
    expect(_frame(1), findsOneWidget);
  });

  testWidgets('a failed save keeps showing the saved layout, not the default', (
    tester,
  ) async {
    final layout = _two();
    final previous = SharedPreferencesStorePlatform.instance;
    addTearDown(() => SharedPreferencesStorePlatform.instance = previous);
    final store = _FailingStore({
      'flutter.$panelLayoutsJsonKey': jsonEncode({
        'version': 1,
        'portrait': layout.toJson(),
        'landscape': layout.toJson(),
      }),
    });
    SharedPreferencesStorePlatform.instance = store;
    SharedPreferences.resetStatic();
    tester.view
      ..physicalSize = const Size(400, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [panelEditModeProvider.overrideWith(_Editing.new)],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 800,
              child: PanelGrid(panelBuilder: (p) => Text(p.kind.id)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    store.failWrites = true;
    await _drag(tester, const Offset(100, 100), const Offset(0, 330));

    // Back where it was — and still the saved two panels, not the default.
    expect(_frame(1), findsOneWidget);
    expect(_frame(2), findsOneWidget);
    // The default layout has more panels than the two that were saved.
    expect(_frame(3), findsNothing);
    expect(find.byType(PanelEditor), findsOneWidget);
    expect(
      tester.getRect(find.byKey(const ValueKey('panel_1'))).top,
      closeTo(0, 0.01),
    );
  });
}
