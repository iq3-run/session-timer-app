import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/features/minutes_later/minutes_later_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(WidgetTester tester, DateTime now) async {
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [nowProvider.overrideWith((ref) => Stream.value(now))],
      child: const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: MinutesLaterPanel())),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String _value(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('minutesLaterValue'))).data!;

String _label(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('minutesLaterLabel'))).data!;

void main() {
  final now = DateTime(2026, 12, 19, 1, 21, 40);

  testWidgets('shows the default 10 minutes ahead as H:MM', (tester) async {
    await _pump(tester, now);

    expect(_label(tester), '10分後の時刻');
    expect(_value(tester), '1:31');
  });

  testWidgets('a preset changes the minutes', (tester) async {
    await _pump(tester, now);

    await tester.tap(find.byKey(const Key('minutesLaterPreset30')));
    await tester.pumpAndSettle();

    expect(_label(tester), '30分後の時刻');
    expect(_value(tester), '1:51');
  });

  testWidgets('the 1-minute buttons step the minutes', (tester) async {
    await _pump(tester, now);

    await tester.tap(find.byKey(const Key('minutesLaterPlus')));
    await tester.pumpAndSettle();
    expect(_label(tester), '11分後の時刻');
    expect(_value(tester), '1:32');

    await tester.tap(find.byKey(const Key('minutesLaterMinus')));
    await tester.tap(find.byKey(const Key('minutesLaterMinus')));
    await tester.pumpAndSettle();
    expect(_label(tester), '9分後の時刻');
    expect(_value(tester), '1:30');
  });

  testWidgets('the switch rounds the time up to 5 minutes', (tester) async {
    await _pump(tester, now);
    expect(_value(tester), '1:31');

    await tester.tap(find.byKey(const Key('minutesLaterRoundUp')));
    await tester.pumpAndSettle();

    expect(_value(tester), '1:35');
  });

  testWidgets('follows the clock as time passes', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          nowProvider.overrideWith(
            (ref) => Stream.fromIterable([
              DateTime(2026, 12, 19, 1, 21, 59),
              DateTime(2026, 12, 19, 1, 22),
            ]),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: MinutesLaterPanel())),
      ),
    );
    await tester.pumpAndSettle();

    // The last tick (1:22:00) is what is shown: 10 minutes later is 1:32.
    expect(_value(tester), '1:32');
  });

  testWidgets('tapping the switch label toggles it too', (tester) async {
    await _pump(tester, now);

    await tester.tap(find.text('5分刻みに切り上げ'));
    await tester.pumpAndSettle();

    expect(_value(tester), '1:35');
  });

  testWidgets('the buttons are announced as buttons, and the preset in '
      'use as selected', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, now);

    expect(
      tester.getSemantics(find.byKey(const Key('minutesLaterPreset10'))),
      matchesSemantics(
        label: '10分後に設定',
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.byKey(const Key('minutesLaterPreset5'))),
      matchesSemantics(
        label: '5分後に設定',
        isButton: true,
        hasSelectedState: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });
}
