import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/clock/clock_screen.dart';
import 'package:session_timer/features/clock_drift/clock_drift.dart';
import 'package:session_timer/features/panels/panel_edit_mode.dart';
import 'package:session_timer/features/panels/panel_grid.dart';
import 'package:session_timer/features/settings/settings_gear_button.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _drift = StreamProvider<Duration?>((ref) => const Stream.empty());

void main() {
  const long = Duration(hours: 23, minutes: 59);
  final message = find.textContaining('端末の時計が');
  final close = find.ancestor(
    of: find.byTooltip('時計のずれの案内を閉じる'),
    matching: find.byType(IconButton),
  );
  late StreamController<Duration?> drifts;

  setUp(() => drifts = StreamController());
  tearDown(() => unawaited(drifts.close()));

  Future<void> tell(WidgetTester tester, Duration? drift) async {
    drifts.add(drift);
    await tester.pump();
    await tester.pump();
  }

  Future<ProviderContainer> show(
    WidgetTester tester,
    Size size, {
    double textScale = 1,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clockDriftProvider.overrideWith((ref) => ref.watch(_drift).value),
          _drift.overrideWith((ref) => drifts.stream),
        ],
        child: const MaterialApp(home: ClockScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    return ProviderScope.containerOf(tester.element(find.byType(ClockScreen)));
  }

  for (final (size, textScale, beside) in [
    (const Size(360, 780), 1.0, false),
    (const Size(320, 640), 2.0, false),
    (const Size(583, 400), 1.0, false),
    (const Size(584, 400), 1.0, true),
    (const Size(780, 360), 1.0, true),
    (const Size(640, 320), 2.0, true),
  ]) {
    testWidgets('shows in full at $size and text x$textScale', (tester) async {
      await show(tester, size, textScale: textScale);
      // Panels may overflow at a large text size, notice or not.
      if (textScale > 1) tester.takeException();
      expect(message, findsNothing);
      final gridBefore = tester.getRect(find.byType(PanelGrid));
      final gridElement = tester.element(find.byType(PanelGrid));

      await tell(tester, long);

      if (textScale == 1) expect(tester.takeException(), isNull);
      expect(
        tester.element(find.byType(PanelGrid)),
        same(gridElement),
        reason: 'the panels keep their state',
      );
      expect(
        tester.getSemantics(message),
        isSemantics(isLiveRegion: true),
      );
      final line = tester.getRect(message);
      expect(line.left, greaterThanOrEqualTo(0));
      expect(line.right, lessThanOrEqualTo(tester.getRect(close).left));
      expect(tester.getSize(close).height, kMinInteractiveDimension);
      final buttons = tester.getRect(find.byType(SettingsGearButton));
      final grid = tester.getRect(find.byType(PanelGrid));
      if (beside) {
        expect(grid, gridBefore, reason: 'the panels keep their height');
        expect(line.center.dy, closeTo(buttons.center.dy, 1));
      } else {
        expect(grid.height, gridBefore.height - kMinInteractiveDimension);
        expect(line.top, greaterThanOrEqualTo(buttons.bottom));
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('closed, it stays away even for another drift', (tester) async {
    await show(tester, const Size(360, 780));
    await tell(tester, long);
    await tester.tap(close);
    await tester.pump();
    expect(message, findsNothing);

    await tell(tester, const Duration(seconds: -5));
    expect(message, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('goes by itself when the clock is right, and while the panels '
      'are edited', (tester) async {
    final container = await show(tester, const Size(360, 780));
    await tell(tester, long);
    expect(message, findsOneWidget);
    container.read(panelEditModeProvider.notifier).set(editing: true);
    await tester.pump();
    expect(message, findsNothing);
    container.read(panelEditModeProvider.notifier).set(editing: false);
    await tester.pump();
    expect(message, findsOneWidget);

    await tell(tester, null);
    expect(message, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
