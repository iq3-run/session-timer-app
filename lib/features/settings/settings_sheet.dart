import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/auto_dim/auto_dim_settings.dart';
import 'package:session_timer/features/auto_dim/auto_dim_settings_controller.dart';
import 'package:session_timer/features/flash/flash_points_controller.dart';
import 'package:session_timer/features/keep_screen_on/keep_screen_on_controller.dart';
import 'package:session_timer/features/settings/about_settings_section.dart';
import 'package:session_timer/features/settings/auto_dim_settings_section.dart';
import 'package:session_timer/features/settings/exact_alarm_settings_section.dart';
import 'package:session_timer/features/settings/flash_points_settings_section.dart';
import 'package:session_timer/features/settings/keep_screen_on_settings_section.dart';
import 'package:session_timer/features/settings/ntp_sync_settings_section.dart';
import 'package:session_timer/features/settings/settings_transfer_section.dart';

/// The settings sheet's shell, mirroring docs/session-timer.html's `#sheet`.
/// Flash points (add/remove/flash-toggle/notify-toggle), the keep-screen-on
/// switch, auto-dim and NTP sync are wired to their
/// respective controllers (persisted). The prototype's
/// "週末（マイルストーン）" section now lives in its own dedicated screen
/// (`SessionScheduleScreen`, reachable from `ClockScreen`), not here.
class SettingsSheet extends ConsumerStatefulWidget {
  const SettingsSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: SessionTimerColors.panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => const SettingsSheet(),
    );
  }

  @override
  ConsumerState<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends ConsumerState<SettingsSheet> {
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _sections(context),
          ),
        ),
      ),
    );
  }

  List<Widget> _sections(BuildContext context) {
    final flashPoints =
        ref.watch(flashPointsControllerProvider).value ?? const [];
    return [
      FlashPointsSettingsSection(
        points: flashPoints,
        onAdd: _addFlashPoint,
        onRemove: _removeFlashPoint,
        onToggleFlash: _setFlashEnabled,
        onToggleNotify: _setNotifyEnabled,
      ),
      const ExactAlarmSettingsSection(),
      KeepScreenOnSettingsSection(
        value:
            ref.watch(keepScreenOnControllerProvider).value ??
            defaultKeepScreenOn,
        onChanged: _setKeepScreenOn,
      ),
      AutoDimSettingsSection(
        settings:
            ref.watch(autoDimSettingsControllerProvider).value ??
            const AutoDimSettings(),
        onToggle: _setAutoDimEnabled,
        onDelayChanged: _setAutoDimDelay,
        onLeadChanged: _setAutoDimLead,
      ),
      NtpSyncSettingsSection(
        state: ref.watch(ntpSyncControllerProvider),
        onSync: _syncNtp,
      ),
      const SettingsTransferSection(),
      const AboutSettingsSection(),
      const SizedBox(height: 12),
      FilledButton(
        key: const Key('closeSettingsSheetButton'),
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('閉じる'),
      ),
    ];
  }

  void _setKeepScreenOn(bool enabled) => ref
      .read(keepScreenOnControllerProvider.notifier)
      .setEnabled(enabled: enabled);

  void _setAutoDimEnabled(bool enabled) => ref
      .read(autoDimSettingsControllerProvider.notifier)
      .setEnabled(enabled: enabled);

  void _setAutoDimDelay(int seconds) => ref
      .read(autoDimSettingsControllerProvider.notifier)
      .setDelaySeconds(seconds);

  void _setAutoDimLead(int seconds) => ref
      .read(autoDimSettingsControllerProvider.notifier)
      .setLeadSeconds(seconds);

  void _syncNtp(String host) =>
      ref.read(ntpSyncControllerProvider.notifier).syncNow(host);

  void _addFlashPoint(int minutes) =>
      ref.read(flashPointsControllerProvider.notifier).addPoint(minutes);

  void _removeFlashPoint(int minutes) =>
      ref.read(flashPointsControllerProvider.notifier).removePoint(minutes);

  void _setFlashEnabled(int minutes, {required bool enabled}) => ref
      .read(flashPointsControllerProvider.notifier)
      .setFlashEnabled(minutes, enabled: enabled);

  void _setNotifyEnabled(int minutes, {required bool enabled}) => ref
      .read(flashPointsControllerProvider.notifier)
      .setNotifyEnabled(minutes, enabled: enabled);
}
