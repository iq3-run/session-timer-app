import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/panels/default_panel_layouts.dart';
import 'package:session_timer/features/panels/panel_edit_mode.dart';
import 'package:session_timer/features/panels/panel_editor.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:session_timer/features/panels/panel_registry.dart';
import 'package:session_timer/features/panels/panel_stack.dart';

/// The orientation whose layout applies to [context]'s screen.
PanelOrientation panelOrientationOf(BuildContext context) =>
    switch (MediaQuery.orientationOf(context)) {
      Orientation.portrait => PanelOrientation.portrait,
      Orientation.landscape => PanelOrientation.landscape,
    };

/// Lays the panels out on a grid that fills the space it is given: the
/// layout for the current orientation divides the area into equal cells, and
/// each panel takes the cells it is placed on (see [PanelStack]). While the
/// layout is being edited the panels sit under a [PanelEditor].
class PanelGrid extends ConsumerWidget {
  const PanelGrid({this.panelBuilder = buildPanel, super.key});

  /// Overridable so tests can place simple widgets.
  final PanelBuilder panelBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orientation = panelOrientationOf(context);
    final layout =
        (ref.watch(panelLayoutsControllerProvider).value ?? defaultPanelLayouts)
            .of(orientation);
    final editing = ref.watch(panelEditModeProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        final cellWidth = constraints.maxWidth / layout.columns;
        final cellHeight = constraints.maxHeight / layout.rows;
        if (editing) {
          return PanelEditor(
            key: ValueKey(orientation),
            layout: layout,
            orientation: orientation,
            cellWidth: cellWidth,
            cellHeight: cellHeight,
            panelBuilder: panelBuilder,
          );
        }
        return PanelStack(
          layout: layout,
          cellWidth: cellWidth,
          cellHeight: cellHeight,
          panelBuilder: panelBuilder,
        );
      },
    );
  }
}
