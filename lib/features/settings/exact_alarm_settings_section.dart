import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/notifications/notification_service.dart';
import 'package:session_timer/features/settings/settings_sheet_widgets.dart';

/// Shows whether notifications can fire at their exact time, with a button to
/// allow it. Empty where there is no such permission (not Android).
class ExactAlarmSettingsSection extends ConsumerStatefulWidget {
  const ExactAlarmSettingsSection({super.key});

  @override
  ConsumerState<ExactAlarmSettingsSection> createState() =>
      _ExactAlarmSettingsSectionState();
}

class _ExactAlarmSettingsSectionState
    extends ConsumerState<ExactAlarmSettingsSection>
    with WidgetsBindingObserver {
  bool? _allowed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // The permission is granted on a system screen, outside the app.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    try {
      final allowed = await ref
          .read(notificationServiceProvider)
          .exactAlarmsAllowed();
      if (mounted) setState(() => _allowed = allowed);
    } on Object catch (e) {
      debugPrint('Could not read the exact alarm permission: $e');
    }
  }

  Future<void> _request() async {
    try {
      await ref.read(notificationServiceProvider).requestExactAlarms();
    } on Object catch (e) {
      debugPrint('Could not request the exact alarm permission: $e');
    }
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final allowed = _allowed;
    if (allowed == null) return const SizedBox.shrink();
    return SettingsSection(
      title: '通知の時刻',
      children: [
        _statusRow(allowed: allowed),
        if (!allowed) _delayNote(),
      ],
    );
  }

  Widget _statusRow({required bool allowed}) => SettingsRowContainer(
    children: [
      Expanded(
        child: Text(
          allowed ? '正確な時刻の通知: 許可されています' : '正確な時刻の通知: 許可されていません',
          style: const TextStyle(color: SessionTimerColors.white),
        ),
      ),
      if (!allowed) _allowButton(),
    ],
  );

  Widget _allowButton() => TextButton(
    key: const Key('requestExactAlarmsButton'),
    onPressed: () => unawaited(_request()),
    child: const Text('許可する'),
  );

  Widget _delayNote() => const Text(
    '許可がないと、通知が遅れることがあります。',
    style: TextStyle(color: SessionTimerColors.muted, fontSize: 12),
  );
}
