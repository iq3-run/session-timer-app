import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';

/// Whether the LINE unread panel is on either orientation's layout. The app
/// only connects to the add-on while it is, so a user who never adds the
/// panel never has another app bound to or woken up.
final lineUnreadPanelPlacedProvider = Provider<bool>((ref) {
  final layouts = ref.watch(panelLayoutsControllerProvider).value;
  if (layouts == null) return false;
  bool has(PanelLayout layout) =>
      layout.placements.any((p) => p.kind == PanelKind.lineUnread);
  return has(layouts.portrait) || has(layouts.landscape);
});
