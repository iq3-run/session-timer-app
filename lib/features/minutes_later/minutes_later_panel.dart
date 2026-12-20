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
  const MinutesLaterPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings =
        ref.watch(minutesLaterControllerProvider).value ??
        const MinutesLaterSettings();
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
                onTap: () => notifier.addMinutes(-1),
              ),
              for (final preset in minutesLaterPresets)
                _StepButton(
                  key: Key('minutesLaterPreset$preset'),
                  label: '$preset',
                  semanticsLabel: '$preset分後に設定',
                  selected: settings.minutes == preset,
                  onTap: () => notifier.setMinutes(preset),
                ),
              _StepButton(
                key: const Key('minutesLaterPlus'),
                label: '+1',
                semanticsLabel: '1分増やす',
                onTap: () => notifier.addMinutes(1),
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
                      notifier.setRoundUpToFive(roundUp: value),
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

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.label,
    required this.semanticsLabel,
    required this.onTap,
    this.selected = false,
    super.key,
  });

  final String label;
  final String semanticsLabel;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              border: Border.all(
                color: selected
                    ? SessionTimerColors.amber
                    : SessionTimerColors.line,
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              label,
              style: SessionTimerTextStyles.label.copyWith(
                color: selected ? SessionTimerColors.amber : null,
                // Not only colour marks the selected preset.
                fontWeight: selected ? FontWeight.w700 : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
