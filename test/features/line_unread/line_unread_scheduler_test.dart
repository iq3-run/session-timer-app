import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:session_timer/features/line_unread/line_unread_bridge.dart';
import 'package:session_timer/features/line_unread/line_unread_scheduler.dart';
import 'package:session_timer/features/line_unread/line_unread_settings.dart';
import 'package:session_timer/features/line_unread/line_unread_settings_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_line_unread_bridge.dart';

Future<({ProviderContainer container, FakeLineUnreadBridge bridge})> _pump(
  WidgetTester tester, {
  bool withChat = true,
}) async {
  SharedPreferences.setMockInitialValues({});
  final bridge = FakeLineUnreadBridge();
  final container = ProviderContainer(
    overrides: [lineUnreadBridgeProvider.overrideWithValue(bridge)],
  );
  addTearDown(container.dispose);
  final settings = container.read(
    lineUnreadSettingsControllerProvider.notifier,
  );
  await container.read(lineUnreadSettingsControllerProvider.future);
  if (withChat) {
    await settings.addChat(const WatchedChat(chatId: 'a', name: 'A'));
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const LineUnreadScheduler(child: SizedBox.shrink()),
    ),
  );
  await tester.pumpAndSettle();
  return (container: container, bridge: bridge);
}

void _background(WidgetTester tester) {
  [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);
}

void _foreground(WidgetTester tester) {
  [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);
}

void main() {
  group('LineUnreadScheduler', () {
    testWidgets('connects when mounted in the foreground', (tester) async {
      final s = await _pump(tester);
      expect(s.bridge.connects.single.chatIds, ['a']);
    });

    testWidgets('lets go in the background and connects again on return', (
      tester,
    ) async {
      final s = await _pump(tester);
      _background(tester);
      await tester.pumpAndSettle();
      expect(s.bridge.disconnects, 1);
      _foreground(tester);
      await tester.pumpAndSettle();
      expect(s.bridge.connects, hasLength(2));
    });

    testWidgets('a system dialog (inactive) is not leaving the app', (
      tester,
    ) async {
      final s = await _pump(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(s.bridge.disconnects, 0);
      expect(s.bridge.connects, hasLength(1));
    });

    testWidgets('connects nothing when no conversation is chosen', (
      tester,
    ) async {
      final s = await _pump(tester, withChat: false);
      expect(s.bridge.connects, isEmpty);
    });

    testWidgets('lets go when the app root goes away', (tester) async {
      final s = await _pump(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(s.bridge.disconnects, 1);
    });
  });
}
