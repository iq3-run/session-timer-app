import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/settings/about_settings_section.dart';

void main() {
  testWidgets('the button opens the list of bundled licences', (tester) async {
    LicenseRegistry.addLicense(
      () => Stream.value(
        const LicenseEntryWithLineBreaks(['fake_package'], 'fake licence'),
      ),
    );
    addTearDown(LicenseRegistry.reset);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: AboutSettingsSection())),
    );

    await tester.tap(find.byKey(const Key('showLicensesButton')));
    await tester.pumpAndSettle();

    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.text('session_timer'), findsOneWidget);
    expect(find.text('fake_package'), findsOneWidget);
  });
}
