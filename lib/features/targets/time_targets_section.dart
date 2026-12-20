import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/duration_format.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/core/clock/time_of_day_resolver.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/targets/target_title_edit.dart';
import 'package:session_timer/features/targets/time_target.dart';
import 'package:session_timer/features/targets/time_targets_controller.dart';

class TimeTargetsSection extends ConsumerWidget {
  const TimeTargetsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final targets = ref.watch(timeTargetsControllerProvider).value ?? const [];
    return Column(
      children: [
        for (final target in targets) _TimeTargetRow(target: target),
        const _AddTargetRow(),
      ],
    );
  }
}

class _TimeTargetRow extends ConsumerWidget {
  const _TimeTargetRow({required this.target});

  final TimeTarget target;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _editTarget(context, ref),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Stack(
          children: [
            Column(
              children: [
                Text(
                  target.title != null
                      ? '${target.title} '
                            '${DateFormat('H:mm').format(target.targetTime)}'
                      : '指定時刻 ${DateFormat('H:mm').format(target.targetTime)}',
                  style: SessionTimerTextStyles.label,
                ),
                _TargetCountdown(target: target),
              ],
            ),
            Positioned(
              top: 0,
              right: 0,
              child: IconButton(
                tooltip: 'この指定時刻を削除',
                icon: const Icon(
                  Icons.close,
                  color: SessionTimerColors.muted,
                  size: 16,
                ),
                onPressed: () => ref
                    .read(timeTargetsControllerProvider.notifier)
                    .removeTarget(target.id),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editTarget(BuildContext context, WidgetRef ref) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(target.targetTime),
    );
    if (picked == null || !context.mounted) return;
    final rawTitle = await _promptTargetTitle(context, initial: target.title);
    if (!context.mounted) return;
    final resolved = resolveNextOccurrence(
      picked,
      ref.read(correctedNowProvider)(),
    );
    final edit = resolveTargetTitleEdit(rawTitle);
    await ref
        .read(timeTargetsControllerProvider.notifier)
        .updateTarget(
          target.id,
          resolved,
          title: edit.title,
          clearTitle: edit.clearTitle,
        );
  }
}

class _TargetCountdown extends ConsumerWidget {
  const _TargetCountdown({required this.target});

  final TimeTarget target;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = watchNow(ref);
    final isHit = !now.isBefore(target.targetTime);
    return Text(
      formatCountdown(target.targetTime.difference(now)),
      style: SessionTimerTextStyles.value.copyWith(
        fontSize: 32,
        color: isHit ? SessionTimerColors.red : SessionTimerColors.cyan,
      ),
    );
  }
}

class _AddTargetRow extends ConsumerWidget {
  const _AddTargetRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _addTarget(context, ref),
      child: const Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: Text('＋ 指定時刻を追加', style: SessionTimerTextStyles.label),
      ),
    );
  }

  Future<void> _addTarget(BuildContext context, WidgetRef ref) async {
    final now = ref.read(correctedNowProvider)();
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now),
    );
    if (picked == null || !context.mounted) return;
    final rawTitle = await _promptTargetTitle(context);
    if (!context.mounted) return;
    final resolved = resolveNextOccurrence(
      picked,
      ref.read(correctedNowProvider)(),
    );
    await ref
        .read(timeTargetsControllerProvider.notifier)
        .addTarget(resolved, title: resolveTargetTitleEdit(rawTitle).title);
  }
}

/// Shown after the time picker for both add and edit, so a target's title
/// and time are always set together in one flow. Returns `null` only when
/// the dialog is dismissed without pressing OK (back button, tap outside);
/// confirming with blank text returns `''` instead — callers rely on that
/// distinction to tell "leave the title as is" apart from "clear it".
Future<String?> _promptTargetTitle(BuildContext context, {String? initial}) {
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => _TargetTitleDialog(initial: initial ?? ''),
  );
}

/// Owns its text controller: the dialog keeps being built while it animates
/// out, after `showDialog` has already returned, so a controller disposed by
/// the caller at that point is used after being disposed.
class _TargetTitleDialog extends StatefulWidget {
  const _TargetTitleDialog({required this.initial});

  final String initial;

  @override
  State<_TargetTitleDialog> createState() => _TargetTitleDialogState();
}

class _TargetTitleDialogState extends State<_TargetTitleDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('タイトル（任意）'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(hintText: '例: 朝礼'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('OK'),
        ),
      ],
    );
  }
}
