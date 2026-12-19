import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/panels/panel_grid.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:session_timer/features/panels/panel_registry.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _portrait = PanelLayout(
  columns: 2,
  rows: 4,
  placements: [
    PanelPlacement(
      id: 1,
      kind: PanelKind.clock,
      col: 0,
      row: 0,
      colSpan: 2,
      rowSpan: 1,
    ),
    PanelPlacement(
      id: 2,
      kind: PanelKind.timer,
      col: 1,
      row: 2,
      colSpan: 1,
      rowSpan: 2,
    ),
  ],
);

const _landscape = PanelLayout(
  columns: 4,
  rows: 2,
  placements: [
    PanelPlacement(
      id: 9,
      kind: PanelKind.stopwatch,
      col: 2,
      row: 1,
      colSpan: 2,
      rowSpan: 1,
    ),
  ],
);

Future<void> _pump(
  WidgetTester tester,
  Size size, {
  PanelBuilder? builder,
  PanelLayout? layout,
}) async {
  final portrait = layout ?? _portrait;
  SharedPreferences.setMockInitialValues({
    panelLayoutsJsonKey:
        '{"portrait":${_json(portrait)},"landscape":${_json(_landscape)}}',
  });
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: size.width,
            height: size.height,
            child: PanelGrid(
              panelBuilder: builder ?? (kind) => Text(kind.id),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String _json(PanelLayout l) {
  final placements = l.placements
      .map(
        (p) =>
            '{"id":${p.id},"kind":"${p.kind.id}","col":${p.col},"row":${p.row},'
            '"colSpan":${p.colSpan},"rowSpan":${p.rowSpan}}',
      )
      .join(',');
  return '{"columns":${l.columns},"rows":${l.rows},"placements":[$placements]}';
}

void main() {
  testWidgets('portrait: cells divide the area and panels take their cells', (
    tester,
  ) async {
    await _pump(tester, const Size(400, 800));

    // 2 columns × 4 rows over 400 × 800 → 200 × 200 cells.
    expect(
      tester.getRect(find.byKey(const ValueKey('panel_1'))),
      const Rect.fromLTWH(0, 0, 400, 200),
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('panel_2'))),
      const Rect.fromLTWH(200, 400, 200, 400),
    );
    expect(find.text('clock'), findsOneWidget);
    expect(find.text('timer'), findsOneWidget);
    expect(find.text('stopwatch'), findsNothing);
  });

  testWidgets('landscape uses the landscape layout', (tester) async {
    await _pump(tester, const Size(800, 400));

    // 4 columns × 2 rows over 800 × 400 → 200 × 200 cells.
    expect(
      tester.getRect(find.byKey(const ValueKey('panel_9'))),
      const Rect.fromLTWH(400, 200, 400, 200),
    );
    expect(find.text('stopwatch'), findsOneWidget);
    expect(find.text('clock'), findsNothing);
  });

  testWidgets('a panel is scaled uniformly to fit its cell', (tester) async {
    await _pump(tester, const Size(400, 800));

    // The clock cell is 400 × 200 and the panel is laid out 350 wide, so it
    // is scaled up to the cell's width — and the height follows by the same
    // factor instead of being stretched to the cell.
    final unscaled = tester.getRect(find.text('clock')).size;
    final cell = tester.getRect(find.byKey(const ValueKey('panel_1')));
    expect(unscaled.width, closeTo(400, 0.01));
    expect(unscaled.height, lessThan(cell.height));
    expect(unscaled.height / unscaled.width, lessThan(0.1));
  });

  testWidgets('a panel too tall for its cell is scaled down to fit inside', (
    tester,
  ) async {
    await _pump(
      tester,
      const Size(400, 800),
      builder: (kind) => SizedBox(key: ValueKey(kind), height: 900),
    );

    // The timer cell is 200 × 400; a 350 × 900 panel shrinks by 400/900 so
    // its height fits, rather than being clipped.
    final cell = tester.getRect(find.byKey(const ValueKey('panel_2')));
    final panel = tester.getRect(find.byKey(const ValueKey(PanelKind.timer)));
    expect(panel.height, closeTo(cell.height, 0.01));
    expect(panel.width, lessThanOrEqualTo(cell.width + 0.01));
    expect(panel.top, greaterThanOrEqualTo(cell.top - 0.01));
    expect(panel.bottom, lessThanOrEqualTo(cell.bottom + 0.01));
  });

  testWidgets('a scrollable panel keeps its size and scrolls instead', (
    tester,
  ) async {
    await _pump(
      tester,
      const Size(400, 800),
      layout: const PanelLayout(
        columns: 1,
        rows: 4,
        placements: [
          PanelPlacement(
            id: 1,
            kind: PanelKind.targets,
            col: 0,
            row: 0,
            colSpan: 1,
            rowSpan: 1,
          ),
        ],
      ),
      builder: (kind) => SizedBox(key: ValueKey(kind), height: 900),
    );

    // The cell is 400 × 200. Scaled to its width (400/350) the 900-high list
    // is taller than the cell, and the cell scrolls to reach the rest.
    final cell = tester.getRect(find.byKey(const ValueKey('panel_1')));
    final panel = tester.getRect(find.byKey(const ValueKey(PanelKind.targets)));
    expect(panel.width, closeTo(400, 0.01));
    expect(panel.height, greaterThan(cell.height));

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -300),
    );
    await tester.pump();

    expect(
      tester.getRect(find.byKey(const ValueKey(PanelKind.targets))).top,
      lessThan(cell.top),
    );
  });

  testWidgets('shows the default layout while the stored one is loading', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view
      ..physicalSize = const Size(400, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: PanelGrid(panelBuilder: (kind) => Text(kind.id)),
          ),
        ),
      ),
    );

    // First frame, before the preferences have been read.
    expect(find.text('clock'), findsOneWidget);
  });
}
