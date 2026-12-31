import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/settings/settings_sheet_widgets.dart';

const _applicationName = 'session_timer';

/// The licences of the bundled packages have to travel with the app.
class AboutSettingsSection extends StatelessWidget {
  const AboutSettingsSection({super.key});

  @override
  Widget build(BuildContext context) => SettingsSection(
    title: 'このアプリについて',
    children: [_licenseRow(context)],
  );

  Widget _licenseRow(BuildContext context) => SettingsRowContainer(
    children: [
      const Expanded(
        child: Text(
          'オープンソースライセンス',
          style: TextStyle(color: SessionTimerColors.white),
        ),
      ),
      TextButton(
        key: const Key('showLicensesButton'),
        onPressed: () => showLicensePage(
          context: context,
          applicationName: _applicationName,
        ),
        child: const Text('表示'),
      ),
    ],
  );
}
