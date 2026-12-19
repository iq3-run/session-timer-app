import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/settings/settings_sheet_widgets.dart';
import 'package:session_timer/features/settings_transfer/settings_transfer_dialogs.dart';

/// "設定の書き出し・取り込み": moves the settings (and, optionally, the
/// schedule, plan and target times) to another device as text.
class SettingsTransferSection extends StatelessWidget {
  const SettingsTransferSection({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      title: '設定の書き出し・取り込み',
      children: [
        const Text(
          '機種変更や再インストールのときに、設定を別の端末へ移せます。',
          style: TextStyle(color: SessionTimerColors.muted, fontSize: 12),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                key: const Key('settingsExportButton'),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const ExportSettingsDialog(),
                ),
                child: const Text('書き出す'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                key: const Key('settingsImportButton'),
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const ImportSettingsDialog(),
                ),
                child: const Text('取り込む'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
