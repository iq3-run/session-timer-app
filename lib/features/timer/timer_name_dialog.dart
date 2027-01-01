import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/timer/timer_names_controller.dart';

/// Names timer [number], opened from the gear on its panel while the layout
/// is being edited.
class TimerNameDialog extends ConsumerStatefulWidget {
  const TimerNameDialog({required this.number, super.key});

  final int number;

  static Future<void> show(BuildContext context, int number) =>
      showDialog<void>(
        context: context,
        builder: (_) => TimerNameDialog(number: number),
      );

  @override
  ConsumerState<TimerNameDialog> createState() => _TimerNameDialogState();
}

class _TimerNameDialogState extends ConsumerState<TimerNameDialog> {
  late final _controller = TextEditingController(
    text: ref.read(timerNamesControllerProvider).value?[widget.number],
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final names = ref.read(timerNamesControllerProvider.notifier);
    Navigator.of(context).pop();
    await names.setName(widget.number, _controller.text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      // Scrolls instead of overflowing above the keyboard in landscape.
      scrollable: true,
      title: Text('タイマー${widget.number}の名前'),
      content: TextField(
        key: const Key('timerNameField'),
        controller: _controller,
        autofocus: true,
        maxLength: maxTimerNameLength,
        decoration: const InputDecoration(
          hintText: '例: 休憩',
          helperText: '空にすると番号に戻ります',
        ),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        TextButton(
          key: const Key('timerNameSaveButton'),
          onPressed: _save,
          child: const Text('OK'),
        ),
      ],
    );
  }
}
