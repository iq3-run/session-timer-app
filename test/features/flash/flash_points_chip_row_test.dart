import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/features/completion/completion_time_controller.dart';
import 'package:session_timer/features/completion/completion_time_state.dart';
import 'package:session_timer/features/flash/flash_event.dart';
import 'package:session_timer/features/flash/flash_point_config.dart';
import 'package:session_timer/features/flash/flash_points_chip_row.dart';
import 'package:session_timer/features/flash/flash_points_controller.dart';
import 'package:session_timer/features/flash/flash_queue_controller.dart';

class _FixedCompletionController extends CompletionTimeController {
  _FixedCompletionController(this._value);
  final CompletionTimeState _value;
  @override
  Future<CompletionTimeState> build() async => _value;
}

class _FixedFlashQueueController extends FlashQueueController {
  _FixedFlashQueueController(this._firedIds);
  final Set<String> _firedIds;
  @override
  FlashQueueState build() => FlashQueueState(firedIds: _firedIds);
}

class _FixedFlashPointsController extends FlashPointsController {
  _FixedFlashPointsController(this._value);
  final List<FlashPointConfig> _value;
  @override
  Future<List<FlashPointConfig>> build() async => _value;
}

class _MutableFlashPointsController extends FlashPointsController {
  _MutableFlashPointsController(this._initial);
  final List<FlashPointConfig> _initial;
  @override
  Future<List<FlashPointConfig>> build() async => _initial;

  void setPoints(List<FlashPointConfig> points) => state = AsyncData(points);
}

List<FlashPointConfig> _allEnabled(List<int> minutes) => [
  for (final m in minutes) FlashPointConfig(minutes: m),
];

Future<void> _pump(
  WidgetTester tester, {
  required DateTime now,
  CompletionTimeState completion = const CompletionTimeState(),
  Set<String> firedIds = const {},
  List<FlashPointConfig>? flashPoints,
  double? width,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        nowProvider.overrideWith((ref) => Stream.value(now)),
        completionTimeControllerProvider.overrideWith(
          () => _FixedCompletionController(completion),
        ),
        flashQueueControllerProvider.overrideWith(
          () => _FixedFlashQueueController(firedIds),
        ),
        flashPointsControllerProvider.overrideWith(
          () => _FixedFlashPointsController(
            flashPoints ?? _allEnabled(defaultCompletionFlashPointsMinutes),
          ),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: width == null
              ? const FlashPointsChipRow()
              : Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: width,
                    child: const FlashPointsChipRow(),
                  ),
                ),
        ),
      ),
    ),
  );
  // The first frame has the wall clock; the second has the faked `now`.
  await tester.pump();
  await tester.pump();
}

int _chipCount(WidgetTester tester) =>
    find.textContaining('フラッシュ').evaluate().length;

void main() {
  group('flashChipsThatFit', () {
    test('as many as fit, between 1 and 3', () {
      int fit(double available) => flashChipsThatFit(
        available: available,
        chipWidth: 100,
        reserved: 20,
      );
      expect(fit(1000), 3);
      expect(fit(320), 3);
      expect(fit(319), 2);
      expect(fit(220), 2);
      expect(fit(219), 1);
      expect(fit(121), 1);
    });

    test('shows one even when not even one fits', () {
      expect(
        flashChipsThatFit(available: 50, chipWidth: 100, reserved: 20),
        1,
      );
      expect(
        flashChipsThatFit(available: 0, chipWidth: 100, reserved: 20),
        1,
      );
    });

    test('shows the most when the width is unbounded', () {
      expect(
        flashChipsThatFit(
          available: double.infinity,
          chipWidth: 100,
          reserved: 20,
        ),
        3,
      );
    });
  });

  group('FlashPointsChipRow in a narrow panel', () {
    final target = DateTime(2099, 1, 1, 12);
    final completion = CompletionTimeState(
      targetEpochMs: target.millisecondsSinceEpoch,
    );
    final now = target.subtract(const Duration(hours: 3));

    // The panel is laid out at 220 to 350 wide (panelDesignWidthFor).
    for (final width in [220.0, 273.0, 300.0, 350.0]) {
      testWidgets('does not overflow at $width', (tester) async {
        await _pump(tester, now: now, completion: completion, width: width);
        expect(tester.takeException(), isNull);
        expect(_chipCount(tester), inInclusiveRange(1, 3));
      });
    }

    testWidgets('a far-off completion time (long countdowns) still fits', (
      tester,
    ) async {
      final far = DateTime(2099, 1, 1, 12);
      // Two months ahead: the countdowns are 1400+ hours, wider than the
      // labels, so they decide how many chips fit.
      await _pump(
        tester,
        now: far.subtract(const Duration(days: 60)),
        completion: CompletionTimeState(
          targetEpochMs: far.millisecondsSinceEpoch,
        ),
        width: 310,
      );
      expect(tester.takeException(), isNull);
      expect(_chipCount(tester), 1);
    });

    testWidgets('shows fewer chips when the row is narrower', (tester) async {
      await _pump(tester, now: now, completion: completion, width: 350);
      final wide = _chipCount(tester);
      await _pump(tester, now: now, completion: completion, width: 220);
      final narrow = _chipCount(tester);
      expect(narrow, lessThan(wide));
      expect(narrow, 1);
    });

    testWidgets('the first chip and a trailing mark show at the narrowest', (
      tester,
    ) async {
      await _pump(tester, now: now, completion: completion, width: 220);
      expect(find.text('残120分フラッシュ'), findsOneWidget);
      expect(find.text('残90分フラッシュ'), findsNothing);
      expect(find.text('…'), findsOneWidget);
    });

    testWidgets('a swipe pages by the number shown', (tester) async {
      await _pump(tester, now: now, completion: completion, width: 220);
      await tester.fling(
        find.byType(FlashPointsChipRow),
        const Offset(-150, 0),
        800,
      );
      await tester.pump();
      expect(find.text('残90分フラッシュ'), findsOneWidget);
      expect(find.text('残120分フラッシュ'), findsNothing);
      expect(find.text('…'), findsNWidgets(2));
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('a custom page stays valid when the row gets wider', (
      tester,
    ) async {
      // At 220 only one chip shows, so a swipe to the end lands on the last
      // point (a window start of length - 1) ...
      await _pump(tester, now: now, completion: completion, width: 220);
      final points = defaultCompletionFlashPointsMinutes.length;
      for (var i = 0; i < points; i++) {
        await tester.fling(
          find.byType(FlashPointsChipRow),
          const Offset(-150, 0),
          800,
        );
        await tester.pump();
      }
      expect(_chipCount(tester), 1);
      // ... and when the row then gets wide (a rotation) that start is out of
      // range for a window of 3: it must be pulled back, not render nothing.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            nowProvider.overrideWith((ref) => Stream.value(now)),
            completionTimeControllerProvider.overrideWith(
              () => _FixedCompletionController(completion),
            ),
            flashQueueControllerProvider.overrideWith(
              () => _FixedFlashQueueController(const {}),
            ),
            flashPointsControllerProvider.overrideWith(
              () => _FixedFlashPointsController(
                _allEnabled(defaultCompletionFlashPointsMinutes),
              ),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: 800, child: FlashPointsChipRow()),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(_chipCount(tester), 3);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('a big text scale shrinks the row instead of overflowing', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pump(tester, now: now, completion: completion, width: 220);
      expect(tester.takeException(), isNull);
      expect(_chipCount(tester), 1);
      // The chip itself is drawn inside the 220, scaled down.
      final chip = tester.getRect(find.text('残120分フラッシュ'));
      expect(chip.left, greaterThanOrEqualTo(0));
      expect(chip.right, lessThanOrEqualTo(220));
    });
  });

  group('FlashPointsChipRow', () {
    testWidgets('renders nothing when no completion time is set', (
      tester,
    ) async {
      await _pump(tester, now: DateTime(2099));

      expect(find.text('残120分フラッシュ'), findsNothing);
    });

    testWidgets('renders nothing when the flash-point list is empty', (
      tester,
    ) async {
      final target = DateTime(2099, 1, 1, 12);
      await _pump(
        tester,
        now: target.subtract(const Duration(hours: 3)),
        completion: CompletionTimeState(
          targetEpochMs: target.millisecondsSinceEpoch,
        ),
        flashPoints: const [],
      );

      expect(find.byType(FlashPointsChipRow), findsOneWidget);
      expect(find.textContaining('フラッシュ'), findsNothing);
    });

    testWidgets('shows all points without paging when there are fewer than '
        'a full window', (tester) async {
      final target = DateTime(2099, 1, 1, 12);
      await _pump(
        tester,
        now: target.subtract(const Duration(hours: 3)),
        completion: CompletionTimeState(
          targetEpochMs: target.millisecondsSinceEpoch,
        ),
        flashPoints: _allEnabled(const [10, 5]),
      );

      expect(find.text('残10分フラッシュ'), findsOneWidget);
      expect(find.text('残5分フラッシュ'), findsOneWidget);
      expect(find.text('…'), findsNothing);
    });

    testWidgets('shows the next 3 not-yet-fired points by default', (
      tester,
    ) async {
      final target = DateTime(2099, 1, 1, 12);
      await _pump(
        tester,
        now: target.subtract(const Duration(hours: 3)),
        completion: CompletionTimeState(
          targetEpochMs: target.millisecondsSinceEpoch,
        ),
      );

      expect(find.text('残120分フラッシュ'), findsOneWidget);
      expect(find.text('残90分フラッシュ'), findsOneWidget);
      expect(find.text('残60分フラッシュ'), findsOneWidget);
      expect(find.text('残45分フラッシュ'), findsNothing);
      expect(find.text('…'), findsOneWidget); // trailing ellipsis only
    });

    testWidgets('skips fired points to find the default window', (
      tester,
    ) async {
      final target = DateTime(2099, 1, 1, 12);
      final targetEpochMs = target.millisecondsSinceEpoch;
      await _pump(
        tester,
        now: target.subtract(const Duration(minutes: 80)),
        completion: CompletionTimeState(targetEpochMs: targetEpochMs),
        firedIds: {
          'completion:$targetEpochMs:120',
          'completion:$targetEpochMs:90',
        },
      );

      expect(find.text('残60分フラッシュ'), findsOneWidget);
      expect(find.text('残45分フラッシュ'), findsOneWidget);
      expect(find.text('残30分フラッシュ'), findsOneWidget);
      expect(find.text('…'), findsNWidgets(2)); // leading and trailing
    });

    testWidgets('swipe pages the window and reverts after 5s idle', (
      tester,
    ) async {
      final target = DateTime(2099, 1, 1, 12);
      await _pump(
        tester,
        now: target.subtract(const Duration(hours: 3)),
        completion: CompletionTimeState(
          targetEpochMs: target.millisecondsSinceEpoch,
        ),
      );

      await tester.fling(
        find.byType(FlashPointsChipRow),
        const Offset(-300, 0),
        800,
      );
      await tester.pump();

      expect(find.text('残45分フラッシュ'), findsOneWidget);
      expect(find.text('残120分フラッシュ'), findsNothing);

      await tester.pump(const Duration(seconds: 6));

      expect(find.text('残120分フラッシュ'), findsOneWidget);
    });

    testWidgets(
      'reclamps a swiped-to window when the point list shrinks under it, '
      'instead of rendering blank until the idle revert fires',
      (tester) async {
        final target = DateTime(2099, 1, 1, 12);
        final flashPointsController = _MutableFlashPointsController(
          _allEnabled(defaultCompletionFlashPointsMinutes),
        );
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              nowProvider.overrideWith(
                (ref) =>
                    Stream.value(target.subtract(const Duration(hours: 3))),
              ),
              completionTimeControllerProvider.overrideWith(
                () => _FixedCompletionController(
                  CompletionTimeState(
                    targetEpochMs: target.millisecondsSinceEpoch,
                  ),
                ),
              ),
              flashQueueControllerProvider.overrideWith(
                () => _FixedFlashQueueController(const {}),
              ),
              flashPointsControllerProvider.overrideWith(
                () => flashPointsController,
              ),
            ],
            child: const MaterialApp(
              home: Scaffold(body: FlashPointsChipRow()),
            ),
          ),
        );
        await tester.pump();

        await tester.fling(
          find.byType(FlashPointsChipRow),
          const Offset(-300, 0),
          800,
        );
        await tester.pump();
        expect(find.text('残45分フラッシュ'), findsOneWidget);

        flashPointsController.setPoints(_allEnabled(const [10, 5, 1]));
        await tester.pump();

        expect(find.text('残10分フラッシュ'), findsOneWidget);
        expect(find.text('残5分フラッシュ'), findsOneWidget);
        expect(find.text('残1分フラッシュ'), findsOneWidget);
      },
    );

    testWidgets('hides a point whose flash is off, but keeps one whose only '
        'notify is off', (tester) async {
      final target = DateTime(2099, 1, 1, 12);
      await _pump(
        tester,
        now: target.subtract(const Duration(hours: 3)),
        completion: CompletionTimeState(
          targetEpochMs: target.millisecondsSinceEpoch,
        ),
        flashPoints: const [
          FlashPointConfig(minutes: 10, flashEnabled: false),
          FlashPointConfig(minutes: 5, notifyEnabled: false),
        ],
      );

      expect(find.text('残10分フラッシュ'), findsNothing);
      expect(find.text('残5分フラッシュ'), findsOneWidget);
    });
  });
}
