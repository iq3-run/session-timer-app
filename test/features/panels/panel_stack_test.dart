import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_registry.dart';
import 'package:session_timer/features/panels/panel_stack.dart';
import 'package:shared_preferences/shared_preferences.dart';

PanelLayout _single(PanelKind kind, {int colSpan = 1}) => PanelLayout(
  columns: colSpan,
  rows: 1,
  placements: [
    PanelPlacement(
      id: 1,
      kind: kind,
      col: 0,
      row: 0,
      colSpan: colSpan,
      rowSpan: 1,
    ),
  ],
);

Future<void> _pumpPanel(
  WidgetTester tester, {
  required double cellWidth,
  required double cellHeight,
}) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: cellWidth,
          height: cellHeight,
          child: PanelStack(
            layout: _single(PanelKind.timer),
            cellWidth: cellWidth,
            cellHeight: cellHeight,
            panelBuilder: (_) => const SizedBox(key: Key('probe'), height: 100),
          ),
        ),
      ),
    ),
  );
}

double _laidOutWidth(WidgetTester tester) =>
    tester.getSize(find.byKey(const Key('probe'))).width;

/// How much the panel is magnified on screen.
double _scale(WidgetTester tester) =>
    tester.getRect(find.byKey(const Key('probe'))).width /
    _laidOutWidth(tester);

void main() {
  group('panelDesignWidthFor', () {
    test('is the cell width between the minimum and the design width', () {
      expect(panelDesignWidthFor(280), 280);
    });

    test('never exceeds the design width', () {
      expect(panelDesignWidthFor(900), panelDesignWidth);
    });

    test('never goes below the minimum', () {
      expect(panelDesignWidthFor(100), minPanelDesignWidth);
    });
  });

  group('PanelStack', () {
    testWidgets('lays a panel out at a narrow cell width, not scaled down', (
      tester,
    ) async {
      await _pumpPanel(tester, cellWidth: 280, cellHeight: 400);
      expect(_laidOutWidth(tester), 280);
      expect(_scale(tester), 1);
    });

    testWidgets('scales a panel up in a cell wider than the design width', (
      tester,
    ) async {
      await _pumpPanel(tester, cellWidth: 700, cellHeight: 1000);
      expect(_laidOutWidth(tester), panelDesignWidth);
      expect(_scale(tester), closeTo(2, 0.001));
    });

    testWidgets('scales a panel down in a cell narrower than the minimum', (
      tester,
    ) async {
      await _pumpPanel(tester, cellWidth: 110, cellHeight: 1000);
      expect(_laidOutWidth(tester), minPanelDesignWidth);
      expect(_scale(tester), closeTo(0.5, 0.001));
    });
  });

  group('every panel at the narrowest width', () {
    for (final kind in PanelKind.values) {
      for (final width in [minPanelDesignWidth, 273.0, 300.0]) {
        testWidgets('${kind.id} does not overflow at $width', (tester) async {
          SharedPreferences.setMockInitialValues({});
          tester.view
            ..physicalSize = const Size(800, 2000)
            ..devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                ntpOffsetFetcherProvider.overrideWithValue(
                  (host, {required timeout}) => Future.value(0),
                ),
              ],
              child: MaterialApp(
                home: Scaffold(
                  body: Align(
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: width,
                      height: 1500,
                      child: PanelStack(
                        layout: _single(kind),
                        cellWidth: width,
                        cellHeight: 1500,
                        panelBuilder: buildPanel,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
