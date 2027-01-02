import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/core/clock/ntp_sync_controller.dart';

/// Mounted once at the app root. Checks on every tick of the clock whether the
/// device clock was changed, so that alarms and widgets move with it.
class NtpClockFollower extends ConsumerWidget {
  const NtpClockFollower({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(nowProvider, (_, _) {
      ref.read(ntpSyncControllerProvider.notifier).followDeviceClock();
    });
    return child;
  }
}
