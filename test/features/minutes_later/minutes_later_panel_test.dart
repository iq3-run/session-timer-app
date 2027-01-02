import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/features/minutes_later/minutes_later_panel.dart';
import 'package:session_timer/features/minutes_later/minutes_later_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(WidgetTester tester, DateTime now) async {
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [nowProvider.overrideWith((ref) => Stream.value(now))],
      child: const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: MinutesLaterPanel(number: 1)),
        ),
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

    await tester.tap(find.byKey(const Key('minutesLaterPreset90')));
    await tester.pumpAndSettle();
    expect(_label(tester), '90分後の時刻');
    expect(_value(tester), '2:51');
  });

  testWidgets('the buttons sit side by side, each only as wide as it needs', (
    tester,
  ) async {
    await _pump(tester, now);
    const keys = [
      Key('minutesLaterMinus'),
      Key('minutesLaterPreset15'),
      Key('minutesLaterPreset30'),
      Key('minutesLaterPreset60'),
      Key('minutesLaterPreset90'),
      Key('minutesLaterPlus'),
    ];
    final tops = {for (final k in keys) tester.getTopLeft(find.byKey(k)).dy};
    expect(tops, hasLength(1), reason: 'one row, not one button per line');
    for (final k in keys) {
      expect(tester.getSize(find.byKey(k)).width, lessThan(80));
    }
    // Left to right, in the order they are declared.
    final lefts = [for (final k in keys) tester.getTopLeft(find.byKey(k)).dx];
    expect(lefts, [...lefts]..sort());
  });

  testWidgets('in a narrow panel the buttons wrap, still side by side', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [nowProvider.overrideWith((ref) => Stream.value(now))],
        child: const MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                // The narrowest a panel is ever laid out at.
                width: 220,
                child: SingleChildScrollView(
                  child: MinutesLaterPanel(number: 1),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final rows = {
      for (final k in const [
        Key('minutesLaterMinus'),
        Key('minutesLaterPreset15'),
        Key('minutesLaterPreset30'),
        Key('minutesLaterPreset60'),
        Key('minutesLaterPreset90'),
        Key('minutesLaterPlus'),
      ])
        tester.getTopLeft(find.byKey(k)).dy,
    };
    // Six buttons of 40+ wide do not fit in 220: two or three rows, not six.
    expect(rows.length, inInclusiveRange(2, 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('each panel has its own minutes and rounding', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [nowProvider.overrideWith((ref) => Stream.value(now))],
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  MinutesLaterPanel(number: 1),
                  MinutesLaterPanel(number: 2),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    List<String> shown(String key) => [
      for (final text in tester.widgetList<Text>(find.byKey(Key(key))))
        text.data!,
    ];

    await tester.tap(find.byKey(const Key('minutesLaterPreset30')).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('minutesLaterPlus')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('minutesLaterRoundUp')).last);
    await tester.pumpAndSettle();

    expect(shown('minutesLaterLabel'), ['11分後の時刻', '30分後の時刻']);
    expect(shown('minutesLaterValue'), ['1:32', '1:55']);
  });

  testWidgets('the presets are 15, 30, 60 and 90', (tester) async {
    await _pump(tester, now);
    for (final preset in [15, 30, 60, 90]) {
      expect(find.byKey(Key('minutesLaterPreset$preset')), findsOneWidget);
    }
    for (final gone in [5, 10]) {
      expect(find.byKey(Key('minutesLaterPreset$gone')), findsNothing);
    }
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
        child: const MaterialApp(
          home: Scaffold(body: MinutesLaterPanel(number: 1)),
        ),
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
    await tester.tap(find.byKey(const Key('minutesLaterPreset30')));
    await tester.pumpAndSettle();

    expect(
      tester.getSemantics(find.byKey(const Key('minutesLaterPreset30'))),
      matchesSemantics(
        label: '30分後に設定',
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.byKey(const Key('minutesLaterPreset15'))),
      matchesSemantics(
        label: '15分後に設定',
        isButton: true,
        hasSelectedState: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('the 1-minute buttons also offer a long-press step to '
      'assistive technology', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, now);
    for (final key in ['minutesLaterPlus', 'minutesLaterMinus']) {
      expect(
        tester.getSemantics(find.byKey(Key(key))),
        matchesSemantics(
          label: key == 'minutesLaterPlus' ? '1分増やす' : '1分減らす',
          isButton: true,
          hasSelectedState: true,
          hasTapAction: true,
          hasLongPressAction: true,
        ),
      );
    }
    handle.dispose();
  });

  group('holding +1 / −1', () {
    Future<TestGesture> hold(WidgetTester tester, String key) async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(Key(key))),
      );
      // Until the press counts as a long one.
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
      return gesture;
    }

    testWidgets('steps 5 minutes at once, then keeps going while held', (
      tester,
    ) async {
      await _pump(tester, now);
      final gesture = await hold(tester, 'minutesLaterPlus');
      await tester.pump();
      expect(_label(tester), '15分後の時刻');

      await tester.pump(minutesLaterHoldInterval);
      expect(_label(tester), '20分後の時刻');
      await tester.pump(minutesLaterHoldInterval * 2);
      expect(_label(tester), '30分後の時刻');

      await gesture.up();
      await tester.pumpAndSettle();
      // Let go: it stops, and the release is not also a tap (+1).
      expect(_label(tester), '30分後の時刻');
      await tester.pump(minutesLaterHoldInterval * 5);
      expect(_label(tester), '30分後の時刻');
    });

    testWidgets('minus steps down by 5 and stops at the lower limit', (
      tester,
    ) async {
      await _pump(tester, now);
      final gesture = await hold(tester, 'minutesLaterMinus');
      await tester.pump();
      expect(_label(tester), '5分後の時刻');
      await tester.pump(minutesLaterHoldInterval * 3);
      expect(_label(tester), '1分後の時刻');
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_label(tester), '1分後の時刻');
    });

    testWidgets('a short tap still steps one minute', (tester) async {
      await _pump(tester, now);
      await tester.tap(find.byKey(const Key('minutesLaterPlus')));
      await tester.pumpAndSettle();
      expect(_label(tester), '11分後の時刻');
    });

    testWidgets('holding a preset still selects it', (tester) async {
      await _pump(tester, now);
      final gesture = await hold(tester, 'minutesLaterPreset60');
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_label(tester), '60分後の時刻');
    });

    testWidgets('a cancelled press ends the hold', (tester) async {
      await _pump(tester, now);
      final gesture = await hold(tester, 'minutesLaterPlus');
      await tester.pump();
      expect(_label(tester), '15分後の時刻');
      await gesture.cancel();
      await tester.pump(minutesLaterHoldInterval * 5);
      expect(_label(tester), '15分後の時刻');
    });

    testWidgets('the repeat stops when the panel goes away mid-hold', (
      tester,
    ) async {
      await _pump(tester, now);
      await hold(tester, 'minutesLaterPlus');
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      // A timer left running would fail the test here.
      await tester.pump(minutesLaterHoldInterval * 3);
      expect(tester.takeException(), isNull);
    });
  });
}
