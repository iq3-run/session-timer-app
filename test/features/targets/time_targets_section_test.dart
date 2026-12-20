import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';
import 'package:session_timer/features/targets/time_targets_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _pump(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: TimeTargetsSection()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets('adding a target through the pickers raises no error', (
    tester,
  ) async {
    final container = await _pump(tester);
    await tester.tap(find.text('＋ 指定時刻を追加'));
    await tester.pumpAndSettle();
    // The time picker: accept the initial time.
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    // The title dialog: leave it blank.
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(container.read(timeTargetsControllerProvider).value, hasLength(1));
  });

  testWidgets('adding a target with a title raises no error', (tester) async {
    final container = await _pump(tester);
    await tester.tap(find.text('＋ 指定時刻を追加'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '朝礼');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      container.read(timeTargetsControllerProvider).value!.single.title,
      '朝礼',
    );
  });

  testWidgets('editing a target keeps its title in the dialog and can clear '
      'it', (tester) async {
    final container = await _pump(tester);
    await container
        .read(timeTargetsControllerProvider.notifier)
        .addTarget(DateTime.now().add(const Duration(hours: 1)), title: '朝礼');
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('朝礼'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '朝礼'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      container.read(timeTargetsControllerProvider).value!.single.title,
      isNull,
    );
  });

  testWidgets(
    'dismissing the title dialog still adds the target, untitled, with no '
    'error',
    (tester) async {
      final container = await _pump(tester);
      await tester.tap(find.text('＋ 指定時刻を追加'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      // Tap outside the dialog.
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(container.read(timeTargetsControllerProvider).value, hasLength(1));
    },
  );
}
