import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/duration_format.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/flash/flash_legible_text.dart';
import 'package:session_timer/features/timer/timer_label.dart';
import 'package:session_timer/features/timer/timer_names_controller.dart';
import 'package:session_timer/features/timer/timer_setup_sheet.dart';
import 'package:session_timer/features/timer/timer_state.dart';
import 'package:session_timer/features/timing/timing_controller.dart';
import 'package:session_timer/features/timing/timing_notice.dart';
import 'package:session_timer/features/timing/timing_view.dart';

const _tickInterval = Duration(seconds: 1);

class TimerSection extends ConsumerWidget {
  const TimerSection({required this.number, super.key});

  final int number;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(timingControllerProvider).value;
    final notifier = ref.read(timingControllerProvider.notifier);
    final title = timerTitle(
      ref.watch(timerNamesControllerProvider).value,
      number,
    );
    return Column(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _openSetup(context, ref, title),
          onLongPress: () => notifier.resetTimer(number),
          child: Container(
            padding: const EdgeInsets.only(top: 8),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: SessionTimerColors.line)),
            ),
            child: _TimerBody(view: view, number: number, title: title),
          ),
        ),
        const TimingUnavailableNotice(),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _QuickAddButton(
              number: number,
              label: '+30秒',
              amount: const Duration(seconds: 30),
            ),
            const SizedBox(width: 12),
            _QuickAddButton(
              number: number,
              label: '+1分',
              amount: const Duration(minutes: 1),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _openSetup(
    BuildContext context,
    WidgetRef ref,
    String title,
  ) async {
    final result = await showModalBottomSheet<TimerSetupResult>(
      context: context,
      backgroundColor: SessionTimerColors.panel,
      // Otherwise limited to 9/16 of the screen, too low in landscape.
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => TimerSetupSheet(title: title),
    );
    if (result == null) return;
    await ref
        .read(timingControllerProvider.notifier)
        .startTimer(number, result.mode, result.duration);
  }
}

class _TimerBody extends ConsumerStatefulWidget {
  const _TimerBody({
    required this.view,
    required this.number,
    required this.title,
  });

  final TimingView? view;
  final int number;
  final String title;

  @override
  ConsumerState<_TimerBody> createState() => _TimerBodyState();
}

class _TimerBodyState extends ConsumerState<_TimerBody> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant _TimerBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  // Dedicated 1s ticker, independent of the shared nowProvider the
  // current-time/completion/targets displays tick on — only runs while a
  // timer is actually running, matching StopwatchSection's _ElapsedTime.
  void _syncTicker() {
    final isRunning = widget.view?.state.timer(widget.number).isSet ?? false;
    if (isRunning && _ticker == null) {
      _ticker = Timer.periodic(_tickInterval, (_) {
        if (mounted) setState(() {});
      });
    } else if (!isRunning && _ticker != null) {
      _ticker!.cancel();
      _ticker = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final state = widget.view?.timerAt(now, widget.number);
    final isOverdue = state != null && state.isOverdueAt(now);
    final clockOffset = Duration(
      milliseconds: ref.read(currentNtpOffsetMsProvider)(),
    );
    return Column(
      children: [
        Text(
          timerLabel(widget.title, state, now, clockOffset: clockOffset),
          textAlign: TextAlign.center,
          style: SessionTimerTextStyles.label,
        ),
        FlashLegibleText(_value(state, now), style: _valueStyle(isOverdue)),
        Text(
          _subtitle(state),
          style: const TextStyle(
            fontSize: 11,
            color: SessionTimerColors.muted,
          ),
        ),
        if (widget.view?.state.timer(widget.number).uncertain ?? false)
          const UncertainNotice(),
      ],
    );
  }

  String _value(TimerState? state, DateTime now) {
    if (state == null || !state.isRunning) return '--:--';
    return formatCountdown(state.remainingAt(now));
  }

  TextStyle _valueStyle(bool isOverdue) =>
      SessionTimerTextStyles.value.copyWith(
        color: isOverdue ? SessionTimerColors.red : SessionTimerColors.amber,
      );

  String _subtitle(TimerState? state) {
    if (state == null || !state.isRunning) return 'タップして設定';
    return 'タップで再設定・長押しでリセット';
  }
}

class _QuickAddButton extends ConsumerWidget {
  const _QuickAddButton({
    required this.number,
    required this.label,
    required this.amount,
  });

  final int number;
  final String label;
  final Duration amount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(timingControllerProvider.notifier);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => notifier.addTime(number, amount),
      onLongPress: () => notifier.quickStart(number, amount),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          border: Border.all(color: SessionTimerColors.line),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(label, style: SessionTimerTextStyles.label),
      ),
    );
  }
}
