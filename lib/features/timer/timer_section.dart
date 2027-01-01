import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/duration_format.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/flash/flash_legible_text.dart';
import 'package:session_timer/features/timer/timer_label.dart';
import 'package:session_timer/features/timer/timer_setup_sheet.dart';
import 'package:session_timer/features/timer/timer_state.dart';
import 'package:session_timer/features/timing/timing_controller.dart';
import 'package:session_timer/features/timing/timing_notice.dart';
import 'package:session_timer/features/timing/timing_view.dart';

const _tickInterval = Duration(seconds: 1);

class TimerSection extends ConsumerWidget {
  const TimerSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(timingControllerProvider).value;
    final notifier = ref.read(timingControllerProvider.notifier);
    return Column(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _openSetup(context, ref),
          onLongPress: notifier.resetTimer,
          child: Container(
            padding: const EdgeInsets.only(top: 8),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: SessionTimerColors.line)),
            ),
            child: _TimerBody(view: view),
          ),
        ),
        const TimingUnavailableNotice(),
        const SizedBox(height: 8),
        const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _QuickAddButton(label: '+30秒', amount: Duration(seconds: 30)),
            SizedBox(width: 12),
            _QuickAddButton(label: '+1分', amount: Duration(minutes: 1)),
          ],
        ),
      ],
    );
  }

  Future<void> _openSetup(BuildContext context, WidgetRef ref) async {
    final result = await showModalBottomSheet<TimerSetupResult>(
      context: context,
      backgroundColor: SessionTimerColors.panel,
      builder: (context) => const TimerSetupSheet(),
    );
    if (result == null) return;
    await ref
        .read(timingControllerProvider.notifier)
        .startTimer(result.mode, result.duration);
  }
}

class _TimerBody extends StatefulWidget {
  const _TimerBody({required this.view});

  final TimingView? view;

  @override
  State<_TimerBody> createState() => _TimerBodyState();
}

class _TimerBodyState extends State<_TimerBody> {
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
    final isRunning = widget.view?.state.timer(1).isSet ?? false;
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
    final state = widget.view?.timerAt(now);
    final isOverdue = state != null && state.isOverdueAt(now);
    return Column(
      children: [
        Text(timerLabel(state, now), style: SessionTimerTextStyles.label),
        FlashLegibleText(_value(state, now), style: _valueStyle(isOverdue)),
        Text(
          _subtitle(state),
          style: const TextStyle(
            fontSize: 11,
            color: SessionTimerColors.muted,
          ),
        ),
        if (widget.view?.state.timer(1).uncertain ?? false)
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
  const _QuickAddButton({required this.label, required this.amount});

  final String label;
  final Duration amount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(timingControllerProvider.notifier);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => notifier.addTime(amount),
      onLongPress: () => notifier.quickStart(amount),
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
