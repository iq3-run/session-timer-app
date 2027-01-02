import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/minutes_later/minutes_later_controller.dart';
import 'package:session_timer/features/minutes_later/minutes_later_settings.dart';
import 'package:session_timer/features/minutes_later/minutes_later_time.dart';

/// "今から○分後": the clock time [MinutesLaterSettings.minutes] from now, kept
/// current as time passes, for announcements like "10-minute break, back at
/// 1:30".
class MinutesLaterPanel extends ConsumerWidget {
  const MinutesLaterPanel({required this.number, super.key});

  /// Which of the panels this is: each has its own settings.
  final int number;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = minutesLaterSettingsOf(
      ref.watch(minutesLaterControllerProvider).value,
      number,
    );
    final notifier = ref.read(minutesLaterControllerProvider.notifier);
    final time = minutesLaterTime(
      watchNow(ref),
      settings.minutes,
      roundUpToFive: settings.roundUpToFive,
    );
    return Container(
      padding: const EdgeInsets.only(top: 8),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: SessionTimerColors.line)),
      ),
      child: Column(
        children: [
          Text(
            '${settings.minutes}分後の時刻',
            key: const Key('minutesLaterLabel'),
            style: SessionTimerTextStyles.label,
          ),
          Text(
            DateFormat('H:mm').format(time),
            key: const Key('minutesLaterValue'),
            style: SessionTimerTextStyles.value.copyWith(
              color: SessionTimerColors.white,
            ),
          ),
          const SizedBox(height: 4),
          // Wraps onto a second line when the panel is narrow, rather than
          // overflowing.
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            runSpacing: 6,
            children: [
              _StepButton(
                key: const Key('minutesLaterMinus'),
                label: '−1',
                semanticsLabel: '1分減らす',
                onTap: () => notifier.addMinutes(number, -1),
                onHoldStep: () =>
                    notifier.addMinutes(number, -minutesLaterHoldStep),
                holdLabel: '$minutesLaterHoldStep分減らす',
              ),
              for (final preset in minutesLaterPresets)
                _StepButton(
                  key: Key('minutesLaterPreset$preset'),
                  label: '$preset',
                  semanticsLabel: '$preset分後に設定',
                  selected: settings.minutes == preset,
                  onTap: () => notifier.setMinutes(number, preset),
                ),
              _StepButton(
                key: const Key('minutesLaterPlus'),
                label: '+1',
                semanticsLabel: '1分増やす',
                onTap: () => notifier.addMinutes(number, 1),
                onHoldStep: () =>
                    notifier.addMinutes(number, minutesLaterHoldStep),
                holdLabel: '$minutesLaterHoldStep分増やす',
              ),
            ],
          ),
          MergeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => notifier.setRoundUpToFive(
                    number,
                    roundUp: !settings.roundUpToFive,
                  ),
                  child: const Text(
                    '5分刻みに切り上げ',
                    style: SessionTimerTextStyles.label,
                  ),
                ),
                Switch(
                  key: const Key('minutesLaterRoundUp'),
                  value: settings.roundUpToFive,
                  onChanged: (value) =>
                      notifier.setRoundUpToFive(number, roundUp: value),
                  activeThumbColor: SessionTimerColors.amber,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatefulWidget {
  const _StepButton({
    required this.label,
    required this.semanticsLabel,
    required this.onTap,
    this.onHoldStep,
    this.holdLabel,
    this.selected = false,
    super.key,
  });

  final String label;
  final String semanticsLabel;
  final VoidCallback onTap;

  /// Called once when the button is pressed and held, and again every
  /// [minutesLaterHoldInterval] until it is let go. Null for a button that
  /// only taps.
  final VoidCallback? onHoldStep;

  /// What holding the button does, announced as its long-press action.
  final String? holdLabel;
  final bool selected;

  @override
  State<_StepButton> createState() => _StepButtonState();
}

class _StepButtonState extends State<_StepButton> {
  Timer? _repeat;

  void _startHold() {
    final step = widget.onHoldStep;
    if (step == null) return;
    step();
    _repeat?.cancel();
    _repeat = Timer.periodic(minutesLaterHoldInterval, (_) => step());
  }

  void _stopHold() {
    _repeat?.cancel();
    _repeat = null;
  }

  @override
  void dispose() {
    _stopHold();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return Semantics(
      button: true,
      selected: selected,
      label: widget.semanticsLabel,
      excludeSemantics: true,
      onTap: widget.onTap,
      // A single step for assistive technology, which cannot hold a press.
      onLongPress: widget.onHoldStep,
      onLongPressHint: widget.holdLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPressStart: widget.onHoldStep == null
            ? null
            : (_) => _startHold(),
        // Only a button that repeats registers a long press at all, so a
        // long press on a preset still counts as a tap.
        onLongPressEnd: widget.onHoldStep == null ? null : (_) => _stopHold(),
        onLongPressCancel: widget.onHoldStep == null ? null : _stopHold,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          child: Container(
            // No `alignment` here: it makes a Container fill all the width a
            // Wrap offers, which stacked the buttons one per line.
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              border: Border.all(
                color: selected
                    ? SessionTimerColors.amber
                    : SessionTimerColors.line,
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            // Centres the label in the (at least 40 wide) button without
            // growing past the label's own width.
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                widget.label,
                style: SessionTimerTextStyles.label.copyWith(
                  color: selected ? SessionTimerColors.amber : null,
                  // Not only colour marks the selected preset.
                  fontWeight: selected ? FontWeight.w700 : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
