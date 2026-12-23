import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/schedule/session_event.dart';
import 'package:session_timer/features/schedule/session_event_controller.dart';
import 'package:session_timer/features/schedule/session_schedule_book.dart';
import 'package:session_timer/features/schedule/session_schedule_screen.dart';
import 'package:session_timer/features/schedule/session_schedule_settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'read_events.dart';

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required Widget home,
  Size surfaceSize = const Size(1000, 1400),
  Map<String, Object> initialValues = const {},
}) async {
  SharedPreferences.setMockInitialValues(initialValues);
  await tester.binding.setSurfaceSize(surfaceSize);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: SessionTimerTheme.dark, home: home),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

SessionScheduleBook _book(ProviderContainer c) =>
    c.read(sessionEventControllerProvider).value!;

const _settings = SessionScheduleSettingsScreen();
const _readOnly = SessionScheduleScreen();

Future<void> _addSet(WidgetTester tester, [String? name]) async {
  // With many 組 the chip has scrolled out of the row.
  await tester.ensureVisible(find.byKey(const Key('addScheduleSet')));
  await tester.tap(find.byKey(const Key('addScheduleSet')));
  await tester.pumpAndSettle();
  if (name != null) {
    await tester.enterText(find.byKey(const Key('scheduleSetNameField')), name);
    await tester.pump();
  }
  await tester.tap(find.byKey(const Key('scheduleSetNameSave')));
  await tester.pumpAndSettle();
}

void main() {
  group('日程設定 組', () {
    testWidgets('shows #1 selected and nothing else on a fresh install', (
      tester,
    ) async {
      await _pump(tester, home: _settings);

      expect(find.text('#1'), findsOneWidget);
      expect(find.byKey(const Key('addScheduleSet')), findsOneWidget);
    });

    testWidgets('an empty name adds the next #N and switches to it', (
      tester,
    ) async {
      final container = await _pump(tester, home: _settings);

      await _addSet(tester);
      await _addSet(tester);

      expect(find.text('#2'), findsOneWidget);
      expect(find.text('#3'), findsOneWidget);
      final book = _book(container);
      expect(book.active.name, '#3');
    });

    testWidgets('a typed name is used', (tester) async {
      final container = await _pump(tester, home: _settings);

      await _addSet(tester, '春期');

      expect(find.text('春期'), findsOneWidget);
      expect(
        _book(container).active.name,
        '春期',
      );
    });

    testWidgets('switching 組 swaps the list of dates', (tester) async {
      final container = await _pump(tester, home: _settings);
      await container
          .read(sessionEventControllerProvider.notifier)
          .addEvent(SessionEventType.weekend, DateTime(2026, 8, 21));
      await tester.pumpAndSettle();
      expect(find.text('1WE'), findsOneWidget);

      await _addSet(tester);
      expect(find.text('1WE'), findsNothing);
      expect(find.text('登録されている日程はありません'), findsOneWidget);

      final firstId = (await container.read(
        sessionEventControllerProvider.future,
      )).sets.first.id;
      await tester.tap(find.byKey(Key('selectScheduleSet_$firstId')));
      await tester.pumpAndSettle();
      expect(find.text('1WE'), findsOneWidget);
    });

    testWidgets('rename changes the active 組 and a blank name is refused', (
      tester,
    ) async {
      final container = await _pump(tester, home: _settings);

      await tester.tap(find.byKey(const Key('scheduleSetMenu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('renameScheduleSet')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('scheduleSetNameField')),
        '  ',
      );
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('scheduleSetNameSave')))
            .onPressed,
        isNull,
      );
      await tester.enterText(
        find.byKey(const Key('scheduleSetNameField')),
        '秋期',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('scheduleSetNameSave')));
      await tester.pumpAndSettle();

      expect(find.text('秋期'), findsOneWidget);
      expect(
        _book(container).active.name,
        '秋期',
      );
    });

    testWidgets('delete asks first, states the count, and keeps the others', (
      tester,
    ) async {
      final container = await _pump(tester, home: _settings);
      await _addSet(tester, '秋期');
      await container
          .read(sessionEventControllerProvider.notifier)
          .addEvent(SessionEventType.weekend, DateTime(2026, 8, 21));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('scheduleSetMenu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('removeScheduleSet')));
      await tester.pumpAndSettle();
      expect(find.textContaining('「秋期」'), findsOneWidget);
      expect(find.textContaining('1件'), findsOneWidget);

      // Cancelling removes nothing.
      await tester.tap(find.byKey(const Key('removeScheduleSetCancel')));
      await tester.pumpAndSettle();
      expect(
        _book(container).sets,
        hasLength(2),
      );

      await tester.tap(find.byKey(const Key('scheduleSetMenu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('removeScheduleSet')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('removeScheduleSetConfirm')));
      await tester.pumpAndSettle();

      await tester.pumpAndSettle();
      final book = _book(container);
      expect(book.sets.map((s) => s.name), ['#1']);
      expect(find.text('秋期'), findsNothing);
    });

    testWidgets('the last 組 cannot be deleted', (tester) async {
      await _pump(tester, home: _settings);

      await tester.tap(find.byKey(const Key('scheduleSetMenu')));
      await tester.pumpAndSettle();

      final item = tester.widget<PopupMenuItem<Object?>>(
        find.byKey(const Key('removeScheduleSet')),
      );
      expect(item.enabled, isFalse);
    });

    testWidgets('delete-all names the 組 only when there are several and '
        'leaves the others alone', (tester) async {
      final container = await _pump(tester, home: _settings);
      final notifier = container.read(sessionEventControllerProvider.notifier);
      await notifier.addEvent(SessionEventType.weekend, DateTime(2026, 8, 21));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('deleteAllScheduleEvents')));
      await tester.pumpAndSettle();
      expect(find.textContaining('「#1」'), findsNothing);
      await tester.tap(find.byKey(const Key('deleteAllCancel')));
      await tester.pumpAndSettle();

      final firstId = (await container.read(
        sessionEventControllerProvider.future,
      )).activeId;
      await _addSet(tester, 'B');
      await notifier.addEvent(SessionEventType.workday, DateTime(2026, 9, 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('deleteAllScheduleEvents')));
      await tester.pumpAndSettle();
      expect(find.textContaining('「B」に登録されている1件'), findsOneWidget);
      await tester.tap(find.byKey(const Key('deleteAllConfirm')));
      await tester.pumpAndSettle();

      expect(await readEvents(container), isEmpty);
      await notifier.selectSet(firstId);
      expect(await readEvents(container), hasLength(1));
    });

    testWidgets('many 組 scroll sideways instead of overflowing a narrow '
        'portrait screen', (tester) async {
      await _pump(tester, home: _settings, surfaceSize: const Size(360, 640));
      for (var i = 0; i < 8; i++) {
        await _addSet(tester, '春期春期春期$i');
      }

      expect(tester.takeException(), isNull);
    });
  });

  group('セッションスケジュール 組', () {
    testWidgets('shows no chips while there is only one 組', (tester) async {
      await _pump(tester, home: _readOnly);

      expect(find.text('#1'), findsNothing);
      expect(find.byKey(const Key('addScheduleSet')), findsNothing);
    });

    testWidgets('with several 組 it can switch but not add or delete', (
      tester,
    ) async {
      final container = await _pump(tester, home: _readOnly);
      final notifier = container.read(sessionEventControllerProvider.notifier);
      final firstId = (await container.read(
        sessionEventControllerProvider.future,
      )).activeId;
      await notifier.addEvent(SessionEventType.weekend, DateTime(2026, 8, 21));
      await notifier.addSet(name: 'B');
      await notifier.addEvent(SessionEventType.workday, DateTime(2026, 9, 5));
      await tester.pumpAndSettle();

      expect(find.text('#1'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
      expect(find.byKey(const Key('addScheduleSet')), findsNothing);
      expect(find.byKey(const Key('scheduleSetMenu')), findsNothing);
      expect(find.text('1WD'), findsOneWidget);
      expect(find.text('1WE'), findsNothing);

      await tester.tap(find.byKey(Key('selectScheduleSet_$firstId')));
      await tester.pumpAndSettle();

      expect(find.text('1WE'), findsOneWidget);
      expect(find.text('1WD'), findsNothing);
    });
  });
}
