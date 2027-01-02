import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/clock_drift/clock_drift.dart';

/// One line saying that the device clock is wrong, with a button to close it.
/// Takes no room while there is nothing to say.
class ClockDriftNotice extends ConsumerWidget {
  const ClockDriftNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drift = ref.watch(clockDriftProvider);
    if (drift == null || ref.watch(clockDriftDismissedProvider)) {
      return const SizedBox.shrink();
    }
    return SizedBox(
      height: kMinInteractiveDimension,
      child: Row(
        children: [
          const SizedBox(width: 4),
          Flexible(
            // Shrunk rather than cut off on a narrow screen or with large text.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              // Appears by itself, so a screen reader has to be told.
              child: Semantics(
                liveRegion: true,
                child: Text(
                  clockDriftMessage(drift),
                  maxLines: 1,
                  style: const TextStyle(
                    color: SessionTimerColors.muted,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: '時計のずれの案内を閉じる',
            icon: const Icon(
              Icons.close,
              color: SessionTimerColors.muted,
              size: 16,
            ),
            onPressed: ref.read(clockDriftDismissedProvider.notifier).dismiss,
          ),
        ],
      ),
    );
  }
}
