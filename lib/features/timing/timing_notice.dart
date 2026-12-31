import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/timing/timing_controller.dart';
import 'package:timing_store/timing_store.dart';

const _noticeStyle = TextStyle(fontSize: 11, color: SessionTimerColors.amber);

/// Shown under a value that a reboot may have made wrong.
class UncertainNotice extends StatelessWidget {
  const UncertainNotice({super.key});

  @override
  Widget build(BuildContext context) =>
      const Text('再起動のため、正確でない可能性があります', style: _noticeStyle);
}

/// Says why the stopwatch and timer cannot be used, if they cannot.
class TimingUnavailableNotice extends ConsumerWidget {
  const TimingUnavailableNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = ref.watch(timingControllerProvider).error;
    if (error is! TimingUnavailableException) return const SizedBox.shrink();
    if (error.snapshot is StoreNewerSchema) {
      return const Text('アプリを最新版に更新してください', style: _noticeStyle);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('保存した計測の状態を読み込めません', style: _noticeStyle),
        TextButton(
          onPressed: ref.read(timingControllerProvider.notifier).startOver,
          child: const Text('初期化する'),
        ),
      ],
    );
  }
}
