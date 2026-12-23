import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/schedule/session_event.dart';
import 'package:session_timer/features/schedule/session_schedule_form_helpers.dart';

class DeleteAllScheduleDialog extends StatelessWidget {
  const DeleteAllScheduleDialog({super.key, required this.count, this.setName});

  final int count;

  /// The 組 being emptied. Given only when there is more than one, so the
  /// user can see that the other 組 are left alone.
  final String? setName;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: SessionTimerColors.panel,
      title: const Text(
        'すべての日程を削除',
        style: TextStyle(color: SessionTimerColors.white),
      ),
      content: Text(
        '${setName == null ? '' : '「$setName」に'}登録されている$count件の日程をすべて削除します。'
        '\nこの操作は元に戻せません。',
        style: const TextStyle(color: SessionTimerColors.white),
      ),
      actions: [
        TextButton(
          key: const Key('deleteAllCancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('キャンセル'),
        ),
        FilledButton(
          key: const Key('deleteAllConfirm'),
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('削除'),
        ),
      ],
    );
  }
}

class ManualNumberResult {
  const ManualNumberResult(this.manualNumber, {this.track});

  final int? manualNumber;

  /// The chosen schedule, or null when the dialog had no schedule choice
  /// (the event's type can't be split into schedules).
  final SessionTrack? track;
}

/// Edits an event's displayed number and, for WE/WD (when [initialTrack] is
/// given), which schedule — common, A or B — it belongs to.
class ManualNumberDialog extends StatefulWidget {
  const ManualNumberDialog({
    super.key,
    required this.initial,
    this.initialTrack,
  });

  final int? initial;

  /// Null for a type that has no schedule choice: the selector is not shown.
  final SessionTrack? initialTrack;

  @override
  State<ManualNumberDialog> createState() => _ManualNumberDialogState();
}

class _ManualNumberDialogState extends State<ManualNumberDialog> {
  late final _controller = TextEditingController(
    text: widget.initial?.toString() ?? '',
  );
  late SessionTrack? _track = widget.initialTrack;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      // Scrolls instead of overflowing on a short (landscape) screen with the
      // keyboard up.
      scrollable: true,
      backgroundColor: SessionTimerColors.panel,
      title: Text(
        _track == null ? '番号を編集' : '番号・日程を編集',
        style: const TextStyle(color: SessionTimerColors.white),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const Key('manualNumberDialogField'),
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            style: const TextStyle(color: SessionTimerColors.white),
            decoration: const InputDecoration(
              labelText: '番号（空欄なら自動採番）',
              labelStyle: TextStyle(color: SessionTimerColors.muted),
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (_track case final track?) _trackSelector(track),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        FilledButton(
          key: const Key('manualNumberDialogSave'),
          onPressed: isValidManualNumberText(_controller.text)
              ? () => Navigator.of(context).pop(
                  ManualNumberResult(
                    parseManualNumberText(_controller.text),
                    track: _track,
                  ),
                )
              : null,
          child: const Text('保存'),
        ),
      ],
    );
  }

  Widget _trackSelector(SessionTrack track) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      // The label sits above the buttons: the dialog is narrow, and a row of
      // both overflows a 320-wide screen.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('日程', style: TextStyle(color: SessionTimerColors.muted)),
          const SizedBox(height: 4),
          Semantics(
            label: '日程',
            container: true,
            child: SegmentedButton<SessionTrack>(
              key: const Key('manualNumberDialogTrack'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: SessionTrack.common, label: Text('共通')),
                ButtonSegment(value: SessionTrack.a, label: Text('A')),
                ButtonSegment(value: SessionTrack.b, label: Text('B')),
              ],
              selected: {track},
              onSelectionChanged: (selection) =>
                  setState(() => _track = selection.first),
            ),
          ),
        ],
      ),
    );
  }
}
