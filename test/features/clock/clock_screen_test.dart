import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';
import 'package:session_timer/features/clock/clock_screen.dart';
import 'package:session_timer/features/panels/panel_edit_toolbar.dart';
import 'package:session_timer/features/panels/panel_grid.dart';
import 'package:session_timer/features/settings/settings_gear_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<int> _noNtp(String host, {required Duration timeout}) => Future.value(0);

Future<void> _pump(WidgetTester tester, Size size) async {
  SharedPreferences.setMockInitialValues({});
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [ntpOffsetFetcherProvider.overrideWithValue(_noNtp)],
      child: const MaterialApp(home: ClockScreen()),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  for (final (name, size) in [
    ('portrait', const Size(390, 844)),
    ('landscape', const Size(844, 390)),
    ('small portrait', const Size(320, 480)),
  ]) {
    testWidgets('renders every panel without layout errors ($name)', (
      tester,
    ) async {
      await _pump(tester, size);

      expect(tester.takeException(), isNull);
      expect(find.byType(PanelGrid), findsOneWidget);
      expect(find.byType(SettingsGearButton), findsOneWidget);
      // Every default placement is on screen.
      expect(find.byKey(const ValueKey('panel_1')), findsOneWidget);
      expect(find.byKey(const ValueKey('panel_5')), findsOneWidget);
    });
  }

  testWidgets('the orientation button is on the main screen and in editing', (
    tester,
  ) async {
    await _pump(tester, const Size(390, 844));
    expect(find.byKey(const Key('orientationToggleButton')), findsOneWidget);

    await tester.tap(find.byKey(const Key('panelEditButton')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('orientationToggleButton')), findsOneWidget);
  });

  testWidgets('the edit button turns layout editing on and off', (
    tester,
  ) async {
    await _pump(tester, const Size(390, 844));
    expect(find.byType(PanelEditToolbar), findsNothing);
    expect(find.byKey(const ValueKey('panelFrame_1')), findsNothing);

    await tester.tap(find.byKey(const Key('panelEditButton')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(find.byType(PanelEditToolbar), findsOneWidget);
    expect(find.byKey(const ValueKey('panelFrame_1')), findsOneWidget);

    await tester.tap(find.byKey(const Key('panelEditDoneButton')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(PanelEditToolbar), findsNothing);
    expect(find.byKey(const ValueKey('panelFrame_1')), findsNothing);
    expect(find.byKey(const Key('panelEditButton')), findsOneWidget);
  });

  testWidgets('the grid keeps its size while editing', (tester) async {
    await _pump(tester, const Size(390, 844));
    final before = tester.getRect(find.byType(PanelGrid));

    await tester.tap(find.byKey(const Key('panelEditButton')));
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.getRect(find.byType(PanelGrid)), before);
  });

  for (final (name, size) in [
    ('portrait', const Size(390, 844)),
    ('landscape', const Size(844, 390)),
    ('small portrait', const Size(320, 480)),
  ]) {
    testWidgets('editing renders without layout errors ($name)', (
      tester,
    ) async {
      await _pump(tester, size);
      await tester.tap(find.byKey(const Key('panelEditButton')));
      await tester.pump(const Duration(milliseconds: 100));

      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('back ends editing instead of leaving', (tester) async {
    await _pump(tester, const Size(390, 844));
    await tester.tap(find.byKey(const Key('panelEditButton')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(PanelEditToolbar), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(PanelEditToolbar), findsNothing);
    expect(find.byType(ClockScreen), findsOneWidget);
  });
}
