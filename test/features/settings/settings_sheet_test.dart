import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/clock_reference.dart';
import 'package:session_timer/core/clock/device_clock.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/auto_dim/auto_dim_settings_controller.dart';
import 'package:session_timer/features/keep_screen_on/keep_screen_on_controller.dart';
import 'package:session_timer/features/settings/settings_gear_button.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// Deterministic, network-free stand-in for the real NTP lookup — every
/// test in this file goes through this unless it passes a different
/// fetcher to `_pumpAndOpenSheet` (e.g. to simulate a failure).
Future<int> _fakeNtpOffsetFetcher(String host, {required Duration timeout}) =>
    Future.value(250);

/// Makes the next write report failure — used to force `NtpSyncController`
/// into `AsyncError`, matching the `_FlakyStore` double already duplicated
/// per-file elsewhere in this test suite (e.g.
/// `flash_points_controller_test.dart`).
class _FlakyStore extends InMemorySharedPreferencesStore {
  _FlakyStore.empty() : super.empty();

  bool failNextWrite = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (failNextWrite) {
      failNextWrite = false;
      return Future.value(false);
    }
    return super.setValue(valueType, key, value);
  }
}

Future<void> _pumpAndOpenSheet(
  WidgetTester tester, {
  NtpOffsetFetcher fetcher = _fakeNtpOffsetFetcher,
  SharedPreferencesStorePlatform? store,
  Map<String, Object> preferences = const {},
}) async {
  SharedPreferences.setMockInitialValues(preferences);
  if (store != null) SharedPreferencesStorePlatform.instance = store;
  await tester.binding.setSurfaceSize(const Size(400, 2800));
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    ProviderScope(
      overrides: [ntpOffsetFetcherProvider.overrideWithValue(fetcher)],
      child: MaterialApp(
        theme: SessionTimerTheme.dark,
        home: const Scaffold(body: SettingsGearButton()),
      ),
    ),
  );
  await tester.tap(find.byIcon(Icons.settings));
  await tester.pumpAndSettle();
}

void main() {
  group('SettingsSheet', () {
    testWidgets('gear button opens the sheet with both remaining sections', (
      tester,
    ) async {
      await _pumpAndOpenSheet(tester);

      expect(find.text('完了◯分前フラッシュ'), findsOneWidget);
      expect(find.text('おまけ：時刻同期（NTP風）'), findsOneWidget);
      // The milestone section moved to its own dedicated screen (see
      // SessionScheduleScreen) — the sheet no longer has a third section.
      expect(find.text('おまけ：週末（マイルストーン）'), findsNothing);
    });

    testWidgets('has the export and import buttons, each opening its dialog', (
      tester,
    ) async {
      await _pumpAndOpenSheet(tester);

      await tester.tap(find.byKey(const Key('settingsExportButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('exportGroup_settings')), findsOneWidget);
      expect(find.byKey(const Key('exportGroup_data')), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('閉じる'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('settingsImportButton')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('importTextField')), findsOneWidget);
    });

    testWidgets('seeds the default 12 flash points on first launch', (
      tester,
    ) async {
      await _pumpAndOpenSheet(tester);

      expect(find.text('残り 120 分'), findsOneWidget);
      expect(find.text('残り 10 分'), findsOneWidget);
      expect(find.text('残り 1 分'), findsOneWidget);
    });

    testWidgets('adding a flash point inserts it into the list', (
      tester,
    ) async {
      await _pumpAndOpenSheet(tester);

      await tester.enterText(find.byKey(const Key('flashMinutesField')), '7');
      await tester.tap(find.byKey(const Key('addFlashPointButton')));
      await tester.pumpAndSettle();

      expect(find.text('残り 7 分'), findsOneWidget);
    });

    testWidgets('removing a flash point drops only that point from the '
        'list', (tester) async {
      await _pumpAndOpenSheet(tester);
      expect(find.text('残り 1 分'), findsOneWidget);

      await tester.tap(find.byKey(const Key('removeFlashPoint_1')));
      await tester.pumpAndSettle();

      expect(find.text('残り 1 分'), findsNothing);
      expect(find.text('残り 120 分'), findsOneWidget);
    });

    testWidgets('flash points start with both toggles on', (tester) async {
      await _pumpAndOpenSheet(tester);

      expect(
        tester.widget<Switch>(find.byKey(const Key('flashToggle_1'))).value,
        isTrue,
      );
      expect(
        tester.widget<Switch>(find.byKey(const Key('notifyToggle_1'))).value,
        isTrue,
      );
    });

    testWidgets(
      "turning a point's flash off also forces its notify off and locks "
      'the notify switch',
      (tester) async {
        await _pumpAndOpenSheet(tester);

        await tester.tap(find.byKey(const Key('flashToggle_1')));
        await tester.pumpAndSettle();

        final notifySwitch = tester.widget<Switch>(
          find.byKey(const Key('notifyToggle_1')),
        );
        expect(notifySwitch.value, isFalse);
        expect(notifySwitch.onChanged, isNull);
      },
    );

    testWidgets(
      'turning flash back on does not automatically restore notify',
      (tester) async {
        await _pumpAndOpenSheet(tester);

        await tester.tap(find.byKey(const Key('flashToggle_1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('flashToggle_1')));
        await tester.pumpAndSettle();

        final notifySwitch = tester.widget<Switch>(
          find.byKey(const Key('notifyToggle_1')),
        );
        expect(notifySwitch.value, isFalse);
        expect(notifySwitch.onChanged, isNotNull);
      },
    );

    testWidgets('toggling notify alone leaves flash on', (tester) async {
      await _pumpAndOpenSheet(tester);

      await tester.tap(find.byKey(const Key('notifyToggle_1')));
      await tester.pumpAndSettle();

      expect(
        tester.widget<Switch>(find.byKey(const Key('flashToggle_1'))).value,
        isTrue,
      );
      expect(
        tester.widget<Switch>(find.byKey(const Key('notifyToggle_1'))).value,
        isFalse,
      );
    });

    testWidgets(
      'flash and notify switches expose their label to screen readers',
      (tester) async {
        final handle = tester.ensureSemantics();
        await _pumpAndOpenSheet(tester);

        final flashSemantics = tester.getSemantics(
          find.byKey(const Key('flashToggle_1')),
        );
        final notifySemantics = tester.getSemantics(
          find.byKey(const Key('notifyToggle_1')),
        );

        expect(flashSemantics.label, contains('フラッシュ'));
        expect(notifySemantics.label, contains('通知'));

        handle.dispose();
      },
    );

    testWidgets('keep-screen-on switch starts ON and can be turned off', (
      tester,
    ) async {
      await _pumpAndOpenSheet(tester);
      final toggle = find.byKey(const Key('keepScreenOnToggle'));

      expect(tester.widget<Switch>(toggle).value, isTrue);

      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(tester.widget<Switch>(toggle).value, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(keepScreenOnKey), isFalse);
    });

    testWidgets('keep-screen-on switch exposes its label to screen readers', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpAndOpenSheet(tester);

      final semantics = tester.getSemantics(
        find.byKey(const Key('keepScreenOnToggle')),
      );

      expect(semantics.label, contains('画面を消灯しない'));
      handle.dispose();
    });

    testWidgets('auto-dim starts OFF with the 15 s / 5 s defaults', (
      tester,
    ) async {
      await _pumpAndOpenSheet(tester);

      expect(
        tester.widget<Switch>(find.byKey(const Key('autoDimToggle'))).value,
        isFalse,
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('autoDimDelayField')))
            .controller
            ?.text,
        '15',
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('autoDimLeadField')))
            .controller
            ?.text,
        '5',
      );
    });

    testWidgets('auto-dim toggle and seconds are saved', (tester) async {
      await _pumpAndOpenSheet(tester);

      await tester.tap(find.byKey(const Key('autoDimToggle')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('autoDimDelayField')), '30');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.enterText(find.byKey(const Key('autoDimLeadField')), '8');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(autoDimSettingsJsonKey),
        '{"enabled":true,"delaySeconds":30,"leadSeconds":8}',
      );
    });

    testWidgets('auto-dim seconds out of range are not saved', (tester) async {
      await _pumpAndOpenSheet(tester);

      await tester.tap(find.byKey(const Key('autoDimToggle')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('autoDimDelayField')), '1');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(autoDimSettingsJsonKey),
        '{"enabled":true,"delaySeconds":15,"leadSeconds":5}',
      );
      expect(find.text('範囲外（3〜600）'), findsOneWidget);
    });

    testWidgets('auto-dim seconds are saved when focus leaves the field', (
      tester,
    ) async {
      await _pumpAndOpenSheet(tester);
      await tester.tap(find.byKey(const Key('autoDimToggle')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('autoDimDelayField')), '45');
      await tester.tap(find.byKey(const Key('autoDimLeadField')));
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(autoDimSettingsJsonKey),
        contains('"delaySeconds":45'),
      );
    });

    testWidgets('auto-dim seconds are saved shortly after typing stops', (
      tester,
    ) async {
      await _pumpAndOpenSheet(tester);
      await tester.tap(find.byKey(const Key('autoDimToggle')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('autoDimDelayField')), '50');
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(autoDimSettingsJsonKey),
        contains('"delaySeconds":50'),
      );
    });

    testWidgets('auto-dim seconds typed just before closing the sheet are '
        'kept', (tester) async {
      await _pumpAndOpenSheet(tester);
      await tester.tap(find.byKey(const Key('autoDimToggle')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('autoDimDelayField')), '70');
      await tester.tap(find.byKey(const Key('closeSettingsSheetButton')));
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(autoDimSettingsJsonKey),
        contains('"delaySeconds":70'),
      );
    });

    testWidgets('auto-dim seconds are locked while it is OFF', (tester) async {
      await _pumpAndOpenSheet(tester);

      expect(
        tester
            .widget<TextField>(find.byKey(const Key('autoDimDelayField')))
            .enabled,
        isFalse,
      );
    });

    testWidgets('ntp server field defaults to NICT', (tester) async {
      await _pumpAndOpenSheet(tester);

      expect(
        tester
            .widget<TextField>(find.byKey(const Key('ntpServerHostField')))
            .controller
            ?.text,
        defaultNtpServerHost,
      );
    });

    testWidgets('ntp sync success replaces the status text with the result', (
      tester,
    ) async {
      await _pumpAndOpenSheet(tester);
      expect(find.text('未同期（端末時刻を使用中）'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ntpSyncButton')));
      await tester.pumpAndSettle();

      expect(find.text('未同期（端末時刻を使用中）'), findsNothing);
      expect(find.textContaining('同期完了（誤差補正 250ms）'), findsOneWidget);
    });

    testWidgets('a sync of an earlier run is shown as such', (tester) async {
      final syncedAt = DateTime(2027, 1, 2, 12, 34);
      await _pumpAndOpenSheet(
        tester,
        preferences: {
          clockReferenceKey: ClockReference(
            serverMs: syncedAt.millisecondsSinceEpoch,
            elapsedMs: 1,
            deviceMs: syncedAt.millisecondsSinceEpoch - 250,
            bootCount: null,
            host: defaultNtpServerHost,
          ).encode(),
        },
      );

      expect(
        find.text('前回の同期を使用中（誤差補正 250ms） / 1/2 12:34'),
        findsOneWidget,
      );
    });

    testWidgets('a failure also says that the last sync is still in use', (
      tester,
    ) async {
      var online = true;
      await _pumpAndOpenSheet(
        tester,
        fetcher: (host, {required timeout}) async =>
            online ? 250 : throw Exception('no net'),
      );
      await tester.tap(find.byKey(const Key('ntpSyncButton')));
      await tester.pumpAndSettle();

      online = false;
      await tester.tap(find.byKey(const Key('ntpSyncButton')));
      await tester.pumpAndSettle();

      expect(
        find.textContaining(
          '同期失敗（インターネット接続を確認してください）\n'
          '前回の同期を使用中（誤差補正 250ms） / ',
        ),
        findsOneWidget,
      );
    });

    testWidgets('ntp sync failure shows the failure status text', (
      tester,
    ) async {
      await _pumpAndOpenSheet(
        tester,
        fetcher: (host, {required timeout}) =>
            Future.error(Exception('no net')),
      );

      await tester.tap(find.byKey(const Key('ntpSyncButton')));
      await tester.pumpAndSettle();

      expect(
        find.text('同期失敗（インターネット接続を確認してください）'),
        findsOneWidget,
      );
    });

    testWidgets(
      'an unexpected persistence failure shows the failure status text, '
      'not unsynced',
      (tester) async {
        final previousStore = SharedPreferencesStorePlatform.instance;
        addTearDown(
          () => SharedPreferencesStorePlatform.instance = previousStore,
        );
        final store = _FlakyStore.empty();
        await _pumpAndOpenSheet(tester, store: store);

        store.failNextWrite = true;
        await tester.tap(find.byKey(const Key('ntpSyncButton')));
        await tester.pumpAndSettle();

        expect(
          find.text('同期失敗（インターネット接続を確認してください）'),
          findsOneWidget,
        );
      },
    );

    testWidgets('syncing with a custom host persists that host', (
      tester,
    ) async {
      await _pumpAndOpenSheet(tester);

      await tester.enterText(
        find.byKey(const Key('ntpServerHostField')),
        'pool.ntp.org',
      );
      await tester.tap(find.byKey(const Key('ntpSyncButton')));
      await tester.pumpAndSettle();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(ntpServerHostKey), 'pool.ntp.org');
    });

    testWidgets('syncing with a blank host normalizes the field to NICT', (
      tester,
    ) async {
      await _pumpAndOpenSheet(tester);

      await tester.enterText(find.byKey(const Key('ntpServerHostField')), '  ');
      await tester.tap(find.byKey(const Key('ntpSyncButton')));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<TextField>(find.byKey(const Key('ntpServerHostField')))
            .controller
            ?.text,
        defaultNtpServerHost,
      );
    });

    testWidgets(
      'the synced status text does not change on an unrelated rebuild',
      (tester) async {
        await _pumpAndOpenSheet(tester);
        await tester.tap(find.byKey(const Key('ntpSyncButton')));
        await tester.pumpAndSettle();
        final statusBefore =
            find.textContaining('同期完了').evaluate().single.widget as Text;

        // Adding a flash point mutates flashPointsControllerProvider,
        // which SettingsSheet watches — that's what actually triggers the
        // rebuild this test is guarding against (a plain enterText into an
        // unsubmitted field wouldn't). The NTP status text must stay
        // pinned to the sync's own `lastSyncedAt`, not jump to whatever
        // time this rebuild happens at.
        await tester.enterText(
          find.byKey(const Key('flashMinutesField')),
          '7',
        );
        await tester.tap(find.byKey(const Key('addFlashPointButton')));
        await tester.pumpAndSettle();
        final statusAfter =
            find.textContaining('同期完了').evaluate().single.widget as Text;

        expect(statusAfter.data, statusBefore.data);
      },
    );

    testWidgets('close button dismisses the sheet', (tester) async {
      await _pumpAndOpenSheet(tester);

      await tester.tap(find.byKey(const Key('closeSettingsSheetButton')));
      await tester.pumpAndSettle();

      expect(find.text('完了◯分前フラッシュ'), findsNothing);
    });
  });
}
