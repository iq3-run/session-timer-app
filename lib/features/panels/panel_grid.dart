import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/analog_clock/analog_clock_controller.dart';
import 'package:session_timer/features/panels/default_panel_layouts.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:session_timer/features/panels/panel_registry.dart';

/// Lays the panels out on a grid that fills the space it is given: the
/// layout for the current orientation divides the area into equal cells, and
/// each panel takes the cells it is placed on.
///
/// A panel is laid out at [panelDesignWidth] and then scaled uniformly to fit
/// its cell: it shrinks when the cell is small and grows with a larger one.
/// A [PanelKind.scrollable] panel (a list that grows) is scaled to the cell's
/// width only and scrolls vertically, so a long list stays readable.
class PanelGrid extends ConsumerWidget {
  const PanelGrid({this.panelBuilder = buildPanel, super.key});

  /// Overridable so tests can place simple widgets.
  final PanelBuilder panelBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orientation = switch (MediaQuery.orientationOf(context)) {
      Orientation.portrait => PanelOrientation.portrait,
      Orientation.landscape => PanelOrientation.landscape,
    };
    final layouts =
        ref.watch(panelLayoutsControllerProvider).value ?? defaultPanelLayouts;
    final analogClock =
        ref.watch(analogClockControllerProvider).value?.enabled ?? false;
    final layout = resolvePanelLayout(
      stored: layouts.of(orientation),
      orientation: orientation,
      analogClock: analogClock,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final cellWidth = constraints.maxWidth / layout.columns;
        final cellHeight = constraints.maxHeight / layout.rows;
        return Stack(
          children: [
            for (final placement in layout.placements)
              Positioned(
                key: ValueKey('panel_${placement.id}'),
                left: placement.col * cellWidth,
                top: placement.row * cellHeight,
                width: placement.colSpan * cellWidth,
                height: placement.rowSpan * cellHeight,
                child: ClipRect(
                  child: _fit(
                    placement.kind,
                    SizedBox(
                      width: panelDesignWidth,
                      child: panelBuilder(placement.kind),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _fit(PanelKind kind, Widget child) {
    if (kind.scrollable) {
      // Not the primary scroll view: the same kind may be placed more than
      // once, and they must not share the platform's primary controller.
      return SingleChildScrollView(
        primary: false,
        child: FittedBox(fit: BoxFit.fitWidth, child: child),
      );
    }
    return FittedBox(child: child);
  }
}
