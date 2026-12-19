import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/analog_clock/analog_clock_controller.dart';
import 'package:session_timer/features/analog_clock/analog_clock_settings_sheet.dart';
import 'package:session_timer/features/analog_clock/dial_arcs.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpAndOpen(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(400, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: SessionTimerTheme.dark,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => AnalogClockSettingsSheet.show(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('every source starts filled, with no on/off switch', (
    tester,
  ) async {
    await _pumpAndOpen(tester);

    expect(find.byKey(const Key('analogClockToggle')), findsNothing);
    for (final source in DialSource.values) {
      expect(
        tester
            .widget<Switch>(find.byKey(Key('analogFill_${source.name}')))
            .value,
        isTrue,
      );
    }
  });

  testWidgets('fill and colour changes are saved', (tester) async {
    await _pumpAndOpen(tester);

    await tester.tap(find.byKey(const Key('analogFill_timer')));
    await tester.tap(
      find.byKey(const Key('analogColor_stopwatch_${0xFFAF52DE}')),
    );
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(
      prefs.getString(analogClockJsonKey)!,
    ) as Map<String, dynamic>;
    expect((saved['timer'] as Map)['filled'], isFalse);
    expect((saved['stopwatch'] as Map)['color'], 0xFFAF52DE);
    // What was not touched keeps its default.
    expect((saved['completion'] as Map)['filled'], isTrue);
    expect((saved['completion'] as Map)['color'], 0xFF34C759);
  });

  testWidgets('the colour in use is announced as selected', (tester) async {
    final handle = tester.ensureSemantics();
    await _pumpAndOpen(tester);

    expect(
      tester.getSemantics(
        find.byKey(const Key('analogColor_timer_${0xFF34C759}')),
      ),
      matchesSemantics(
        label: 'タイマーの残りの色: 緑',
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('the close button closes the sheet', (tester) async {
    await _pumpAndOpen(tester);

    await tester.tap(find.byKey(const Key('closeAnalogClockSettingsButton')));
    await tester.pumpAndSettle();

    expect(find.byType(AnalogClockSettingsSheet), findsNothing);
  });
}
