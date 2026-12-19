import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/analog_clock/analog_clock_controller.dart';
import 'package:session_timer/features/analog_clock/analog_clock_settings.dart';
import 'package:session_timer/features/settings/analog_clock_settings_section.dart';

/// The analog clock panel's settings, opened from the gear on the panel while
/// the layout is being edited.
class AnalogClockSettingsSheet extends ConsumerWidget {
  const AnalogClockSettingsSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: SessionTimerColors.panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => const AnalogClockSettingsSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(analogClockControllerProvider.notifier);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnalogClockSettingsSection(
                settings:
                    ref.watch(analogClockControllerProvider).value ??
                    const AnalogClockSettings(),
                onFilledChanged: controller.setFilled,
                onColorChanged: controller.setColor,
              ),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('closeAnalogClockSettingsButton'),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('閉じる'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
