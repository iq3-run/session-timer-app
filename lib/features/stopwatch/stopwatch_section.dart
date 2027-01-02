import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/duration_format.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/stopwatch/stopwatch_state.dart';
import 'package:session_timer/features/timing/timing_controller.dart';
import 'package:session_timer/features/timing/timing_notice.dart';
import 'package:session_timer/features/timing/timing_view.dart';

const _tickInterval = Duration(milliseconds: 100);

/// Narrower than the default padding, so that both buttons fit on one line
/// even in the narrowest panel.
final ButtonStyle _buttonStyle = TextButton.styleFrom(
  padding: const EdgeInsets.symmetric(horizontal: 8),
);

class StopwatchSection extends ConsumerWidget {
  const StopwatchSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(timingControllerProvider).value;
    final notifier = ref.read(timingControllerProvider.notifier);
    final state = view?.stopwatchAt(DateTime.now());
    final idle = view?.state.stopwatch.isIdle ?? true;
    final hasLap = state?.lapStartMs != null;

    return Container(
      padding: const EdgeInsets.only(top: 8),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: SessionTimerColors.line)),
      ),
      child: Column(
        children: [
          GestureDetector(
            // The tappable area is the whole section, not just where the
            // text itself paints — without this, taps landing in the
            // padding or between lines are silently ignored.
            behavior: HitTestBehavior.opaque,
            onTap: notifier.toggleStopwatch,
            onDoubleTap: notifier.restartStopwatch,
            onLongPress: notifier.resetStopwatch,
            child: Column(
              children: [
                Text(_label(state), style: SessionTimerTextStyles.label),
                _ElapsedTime(view: view),
                if (view?.state.stopwatch.uncertain ?? false)
                  const UncertainNotice(),
                // Gives its place to the lap: the panel is scaled to fit its
                // cell, so a line more would shrink all of it.
                if (!hasLap)
                  const Text(
                    'タップで開始/一時停止・長押しでリセット・ダブルタップでリスタート',
                    style: TextStyle(
                      fontSize: 11,
                      color: SessionTimerColors.muted,
                    ),
                  ),
              ],
            ),
          ),
          const TimingUnavailableNotice(),
          // Outside the GestureDetector on purpose: a double-tap recognizer
          // above them would delay these buttons' taps by the double-tap
          // window and let a quick second tap restart the stopwatch.
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton.icon(
                key: const Key('adjustStopwatch'),
                style: _buttonStyle,
                onPressed: state == null
                    ? null
                    : () => _adjust(context, notifier, view!),
                icon: const Icon(Icons.edit, size: 16),
                label: const Text('経過時間を調整'),
              ),
              TextButton.icon(
                key: const Key('lapStopwatch'),
                style: _buttonStyle,
                onPressed: idle ? null : notifier.lapStopwatch,
                icon: const Icon(Icons.flag_outlined, size: 16),
                label: const Text('区間'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _adjust(
    BuildContext context,
    TimingController notifier,
    TimingView view,
  ) async {
    // Truncated to whole seconds and capped, as the dialog shows it, so
    // "unchanged" below means exactly what the user saw.
    final now = DateTime.now();
    final initial = _dialogValue(view.stopwatchAt(now).elapsedAt(now));
    final elapsed = await showDialog<Duration>(
      context: context,
      builder: (_) => _AdjustElapsedDialog(initial: initial),
    );
    // Confirming without editing must not touch a running stopwatch:
    // writing back the snapshot taken when the dialog opened would rewind
    // it by however long the dialog was open.
    if (elapsed == null || elapsed == initial) return;
    await notifier.setElapsed(elapsed);
  }

  Duration _dialogValue(Duration elapsed) {
    final capped = elapsed > _maxElapsed ? _maxElapsed : elapsed;
    return Duration(seconds: capped.inSeconds);
  }

  String _label(StopwatchState? state) {
    // While the store is still loading, `state` is briefly null —
    // treat it the same as the idle state so the label doesn't pop in and
    // shift the layout once loading resolves.
    if (state == null || (!state.isRunning && state.accumulatedMs == 0)) {
      return 'タップして経過時間を計測';
    }
    if (state.isRunning) return '経過時間（計測中）';
    return '経過時間（一時停止）';
  }
}

class _ElapsedTime extends StatefulWidget {
  const _ElapsedTime({required this.view});

  final TimingView? view;

  @override
  State<_ElapsedTime> createState() => _ElapsedTimeState();
}

class _ElapsedTimeState extends State<_ElapsedTime> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant _ElapsedTime oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  // Only ticks at 1/10s while actually running, so the stopwatch's smooth
  // display doesn't cost battery when idle or paused.
  void _syncTicker() {
    final isRunning = widget.view?.state.stopwatch.isRunning ?? false;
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
    final state = widget.view?.stopwatchAt(now);
    final lap = state?.lapAt(now);
    return Column(
      children: [
        Text(
          formatElapsedTenths(state?.elapsedAt(now) ?? Duration.zero),
          style: SessionTimerTextStyles.value.copyWith(
            fontSize: 40,
            color: SessionTimerColors.white,
          ),
        ),
        if (lap != null)
          Text(
            '区間 ${formatElapsedTenths(lap)}',
            key: const Key('lapValue'),
            style: SessionTimerTextStyles.value.copyWith(
              fontSize: 20,
              height: 1,
              color: SessionTimerColors.white,
            ),
          ),
      ],
    );
  }
}

/// Longest value the dialog accepts: 99:59:59 would overflow the display's
/// layout for no practical benefit, so cap at 99 hours' worth of minutes.
const int _maxMinutes = 99 * 60 + 59;
const Duration _maxElapsed = Duration(minutes: _maxMinutes, seconds: 59);

class _AdjustElapsedDialog extends StatefulWidget {
  const _AdjustElapsedDialog({required this.initial});

  final Duration initial;

  @override
  State<_AdjustElapsedDialog> createState() => _AdjustElapsedDialogState();
}

class _AdjustElapsedDialogState extends State<_AdjustElapsedDialog> {
  late final TextEditingController _minutes = TextEditingController(
    text: widget.initial.inMinutes.toString(),
  );
  late final TextEditingController _seconds = TextEditingController(
    text: widget.initial.inSeconds.remainder(60).toString(),
  );
  String? _error;

  @override
  void dispose() {
    _minutes.dispose();
    _seconds.dispose();
    super.dispose();
  }

  void _submit() {
    final minutes = int.tryParse(_minutes.text.trim());
    final seconds = int.tryParse(_seconds.text.trim());
    if (minutes == null ||
        seconds == null ||
        minutes < 0 ||
        minutes > _maxMinutes ||
        seconds < 0 ||
        seconds > 59) {
      setState(() => _error = '分は0〜$_maxMinutes、秒は0〜59の整数で入力してください');
      return;
    }
    Navigator.of(context).pop(Duration(minutes: minutes, seconds: seconds));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('経過時間を調整'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('adjustMinutes'),
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onSubmitted: (_) => _submit(),
                    controller: _minutes,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '分'),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: TextField(
                    key: const Key('adjustSeconds'),
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onSubmitted: (_) => _submit(),
                    controller: _seconds,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '秒'),
                  ),
                ),
              ],
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('adjustCancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        TextButton(
          key: const Key('adjustConfirm'),
          onPressed: _submit,
          child: const Text('設定'),
        ),
      ],
    );
  }
}
