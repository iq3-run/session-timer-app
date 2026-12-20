import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/panels/orientation_toggle_button.dart';

/// Runs the button on a screen of [size] and returns what it asks the
/// platform to allow after a tap, or null when it asked nothing.
Future<List<String>?> _tap(WidgetTester tester, Size size) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  List<String>? requested;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'SystemChrome.setPreferredOrientations') {
        requested = (call.arguments as List).cast<String>();
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );

  await tester.pumpWidget(
    const MaterialApp(home: Scaffold(body: OrientationToggleButton())),
  );
  await tester.tap(find.byKey(const Key('orientationToggleButton')));
  await tester.pump();
  return requested;
}

void main() {
  testWidgets('in portrait it turns the app to landscape', (tester) async {
    final requested = await _tap(tester, const Size(390, 844));
    expect(requested, [
      'DeviceOrientation.landscapeLeft',
      'DeviceOrientation.landscapeRight',
    ]);
    expect(find.byTooltip('横画面にする'), findsOneWidget);
  });

  testWidgets('in landscape it turns the app to portrait', (tester) async {
    final requested = await _tap(tester, const Size(844, 390));
    expect(requested, [
      'DeviceOrientation.portraitUp',
      'DeviceOrientation.portraitDown',
    ]);
    expect(find.byTooltip('縦画面にする'), findsOneWidget);
  });
}
