import 'package:material_ui/material_ui.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_registry.dart';

/// Draws each panel of [layout] on its cells of a grid whose cells are
/// [cellWidth] × [cellHeight].
///
/// A panel is laid out at [panelDesignWidth] (or at the cell's own width when
/// that is narrower, down to [minPanelDesignWidth]) and then scaled uniformly
/// to fit its cell: it shrinks when the cell is small and grows with a larger
/// one.
/// A [PanelKind.scrollable] panel (a list that grows) is scaled to the cell's
/// width only and scrolls vertically, so a long list stays readable.
///
/// With [interactive] false the panels ignore touches (while the layout is
/// edited, the editor handles them).
class PanelStack extends StatelessWidget {
  const PanelStack({
    required this.layout,
    required this.cellWidth,
    required this.cellHeight,
    required this.panelBuilder,
    this.interactive = true,
    super.key,
  });

  final PanelLayout layout;
  final double cellWidth;
  final double cellHeight;
  final PanelBuilder panelBuilder;
  final bool interactive;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        for (final placement in layout.placements)
          Positioned(
            key: ValueKey('panel_${placement.id}'),
            left: placement.col * cellWidth,
            top: placement.row * cellHeight,
            width: placement.colSpan * cellWidth,
            height: placement.rowSpan * cellHeight,
            child: IgnorePointer(
              ignoring: !interactive,
              child: ClipRect(
                child: _fit(
                  placement.kind,
                  SizedBox(
                    width: panelDesignWidthFor(
                      placement.colSpan * cellWidth,
                    ),
                    child: panelBuilder(placement.kind),
                  ),
                ),
              ),
            ),
          ),
      ],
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
