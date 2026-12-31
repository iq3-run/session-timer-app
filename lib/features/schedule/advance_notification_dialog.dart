import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/notifications/advance_notification_settings.dart';
import 'package:session_timer/features/notifications/advance_notification_settings_controller.dart';
import 'package:session_timer/features/schedule/session_event.dart';

Future<void> showAdvanceNotificationDialog(BuildContext context) =>
    showDialog<void>(
      context: context,
      builder: (_) => const _AdvanceNotificationDialog(),
    );

const Map<SessionEventType, String> _typeLabels = {
  SessionEventType.orientation: 'OR',
  SessionEventType.weekend: 'WE',
  SessionEventType.workday: 'WD',
  SessionEventType.classroom: 'CR',
  SessionEventType.specialSession: 'SS',
  SessionEventType.completion: 'CS',
};

class _AdvanceNotificationDialog extends ConsumerWidget {
  const _AdvanceNotificationDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(advanceNotificationSettingsControllerProvider).value ??
        const AdvanceNotificationSettings();
    final notifier = ref.read(
      advanceNotificationSettingsControllerProvider.notifier,
    );
    return AlertDialog(
      backgroundColor: SessionTimerColors.panel,
      title: const Text(
        '○日前の通知',
        style: TextStyle(color: SessionTimerColors.white),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('通知する種別', style: SessionTimerTextStyles.label),
            _typeChips(settings, notifier),
            const SizedBox(height: 12),
            const Text('何日前に通知するか', style: SessionTimerTextStyles.label),
            _dayChips(context, settings, notifier),
            const SizedBox(height: 12),
            _timeButton(context, settings, notifier),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('閉じる'),
        ),
      ],
    );
  }

  Widget _typeChips(
    AdvanceNotificationSettings settings,
    AdvanceNotificationSettingsController notifier,
  ) {
    return Wrap(
      spacing: 8,
      children: [
        for (final entry in _typeLabels.entries)
          FilterChip(
            key: Key('advanceType_${entry.key.name}'),
            label: Text(entry.value),
            selected: settings.types.contains(entry.key),
            onSelected: (on) => notifier.setTypeEnabled(entry.key, enabled: on),
          ),
      ],
    );
  }

  Widget _dayChips(
    BuildContext context,
    AdvanceNotificationSettings settings,
    AdvanceNotificationSettingsController notifier,
  ) {
    return Wrap(
      spacing: 8,
      children: [
        for (final days in settings.daysBefore)
          InputChip(
            key: Key('advanceDays_$days'),
            label: Text('$days日前'),
            onDeleted: () => notifier.removeDaysBefore(days),
          ),
        ActionChip(
          key: const Key('advanceDaysAdd'),
          avatar: const Icon(Icons.add, size: 18),
          label: const Text('追加'),
          onPressed: () => _addDays(context, notifier),
        ),
      ],
    );
  }

  Widget _timeButton(
    BuildContext context,
    AdvanceNotificationSettings settings,
    AdvanceNotificationSettingsController notifier,
  ) {
    final time = TimeOfDay(hour: settings.hour, minute: settings.minute);
    return TextButton.icon(
      key: const Key('advanceTime'),
      icon: const Icon(Icons.schedule),
      label: Text('通知時刻 ${time.format(context)}'),
      onPressed: () async {
        final picked = await showTimePicker(
          context: context,
          initialTime: time,
        );
        if (picked == null) return;
        await notifier.setTime(hour: picked.hour, minute: picked.minute);
      },
    );
  }

  Future<void> _addDays(
    BuildContext context,
    AdvanceNotificationSettingsController notifier,
  ) async {
    final days = await showDialog<int>(
      context: context,
      builder: (_) => const _DaysInputDialog(),
    );
    if (days != null) await notifier.addDaysBefore(days);
  }
}

class _DaysInputDialog extends StatefulWidget {
  const _DaysInputDialog();

  @override
  State<_DaysInputDialog> createState() => _DaysInputDialogState();
}

class _DaysInputDialogState extends State<_DaysInputDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int? get _days {
    final days = int.tryParse(_controller.text);
    final valid = days != null && days >= 1 && days <= maxAdvanceDaysBefore;
    return valid ? days : null;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: SessionTimerColors.panel,
      title: const Text(
        '何日前に通知するか',
        style: TextStyle(color: SessionTimerColors.white),
      ),
      content: TextField(
        key: const Key('advanceDaysField'),
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        style: const TextStyle(color: SessionTimerColors.white),
        decoration: const InputDecoration(
          labelText: '日数（1〜$maxAdvanceDaysBefore）',
          labelStyle: TextStyle(color: SessionTimerColors.muted),
        ),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        TextButton(
          key: const Key('advanceDaysSave'),
          onPressed: _days == null ? null : _submit,
          child: const Text('追加'),
        ),
      ],
    );
  }

  void _submit() {
    final days = _days;
    if (days != null) Navigator.of(context).pop(days);
  }
}
