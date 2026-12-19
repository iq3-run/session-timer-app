import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/settings/settings_sheet_widgets.dart';

/// The "アプリ起動中は画面を消灯しない" switch. [value] and [onChanged] are
/// supplied by the caller, which owns the persisted setting.
class KeepScreenOnSettingsSection extends StatelessWidget {
  const KeepScreenOnSettingsSection({
    required this.value,
    required this.onChanged,
    super.key,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SettingsSection(
      title: '画面表示',
      children: [
        SettingsRowContainer(
          verticalPadding: 4,
          children: [
            Expanded(
              child: MergeSemantics(
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'アプリ起動中は画面を消灯しない',
                        style: TextStyle(color: SessionTimerColors.white),
                      ),
                    ),
                    Switch(
                      key: const Key('keepScreenOnToggle'),
                      value: value,
                      onChanged: onChanged,
                      activeThumbColor: SessionTimerColors.amber,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const Text(
          '端末の設定は変更せず、このアプリを開いている間だけ有効です。',
          style: TextStyle(color: SessionTimerColors.muted, fontSize: 12),
        ),
      ],
    );
  }
}
