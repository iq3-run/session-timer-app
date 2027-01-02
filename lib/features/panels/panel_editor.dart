import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/panels/panel_kind.dart';
import 'package:session_timer/features/panels/panel_layout.dart';
import 'package:session_timer/features/panels/panel_layout_editing.dart';
import 'package:session_timer/features/panels/panel_layouts_controller.dart';
import 'package:session_timer/features/panels/panel_registry.dart';
import 'package:session_timer/features/panels/panel_settings.dart';
import 'package:session_timer/features/panels/panel_stack.dart';
import 'package:session_timer/features/panels/panel_timers.dart';
import 'package:session_timer/features/timer/timer_names_controller.dart';

/// Edge of the round buttons on a selected panel, large enough to tap.
const _controlSize = 40.0;

/// The panel grid while its layout is being edited: the panels (not
/// interactive) with a frame over each. Tapping a frame selects it; a selected
/// panel can be dragged to another spot, resized from its bottom-right
/// handle, removed, and (when it has settings) configured from its gear.
/// Every change snaps to the cells and is saved at once; a change that would
/// overlap another panel or leave the grid simply stops at the last spot that
/// fits.
class PanelEditor extends ConsumerStatefulWidget {
  const PanelEditor({
    required this.layout,
    required this.orientation,
    required this.cellWidth,
    required this.cellHeight,
    required this.panelBuilder,
    super.key,
  });

  /// The saved layout for [orientation].
  final PanelLayout layout;
  final PanelOrientation orientation;
  final double cellWidth;
  final double cellHeight;
  final PanelBuilder panelBuilder;

  @override
  ConsumerState<PanelEditor> createState() => _PanelEditorState();
}

enum _Drag { move, resize }

class _PanelEditorState extends ConsumerState<PanelEditor> {
  int? _selectedId;

  /// The layout while a drag is under way (not saved until it ends).
  PanelLayout? _preview;
  PanelPlacement? _origin;
  _Drag _drag = _Drag.move;
  double _dx = 0;
  double _dy = 0;

  /// A saved-but-not-yet-confirmed change is on its way: no new one meanwhile.
  bool _committing = false;

  PanelLayout get _shown => _preview ?? widget.layout;

  PanelPlacement? _placement(int id) {
    for (final p in widget.layout.placements) {
      if (p.id == id) return p;
    }
    return null;
  }

  void _startDrag(int id, _Drag kind) {
    if (_committing) return;
    final origin = _placement(id);
    if (origin == null) return;
    setState(() {
      _selectedId = id;
      _origin = origin;
      _drag = kind;
      _dx = 0;
      _dy = 0;
    });
  }

  void _updateDrag(DragUpdateDetails details) {
    final origin = _origin;
    if (origin == null) return;
    _dx += details.delta.dx;
    _dy += details.delta.dy;
    final dCol = (_dx / widget.cellWidth).round();
    final dRow = (_dy / widget.cellHeight).round();
    final edited = switch (_drag) {
      _Drag.move => movePanel(
        widget.layout,
        origin.id,
        origin.col + dCol,
        origin.row + dRow,
      ),
      _Drag.resize => resizePanel(
        widget.layout,
        origin.id,
        origin.colSpan + dCol,
        origin.rowSpan + dRow,
      ),
    };
    // Past the last spot that fits, stay where the panel last fit.
    if (edited != null) setState(() => _preview = edited);
  }

  Future<void> _endDrag() async {
    final preview = _preview;
    _origin = null;
    if (preview == null || preview.sameAs(widget.layout)) {
      setState(() => _preview = null);
      return;
    }
    await _save(preview);
  }

  void _cancelDrag() => setState(() {
    _origin = null;
    _preview = null;
  });

  Future<void> _save(PanelLayout layout) async {
    _committing = true;
    try {
      await ref
          .read(panelLayoutsControllerProvider.notifier)
          .setLayout(widget.orientation, layout);
    } finally {
      _committing = false;
      // The saved layout now shows the change (or the save failed and the
      // panel springs back).
      if (mounted) setState(() => _preview = null);
    }
  }

  Future<void> _remove(int id) async {
    if (_committing) return;
    final removed = removePanel(widget.layout, id);
    if (removed == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('最後の 1 枚は削除できません')),
      );
      return;
    }
    _committing = true;
    var replaced = false;
    try {
      replaced = await ref
          .read(panelTimersProvider)
          .replaceLayout(context, widget.orientation, removed);
    } finally {
      _committing = false;
      if (mounted && replaced) setState(() => _selectedId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final selectedPlacement = shown.placements
        .where((p) => p.id == _selectedId)
        .firstOrNull;
    // A selection whose panel is gone (a preset replaced the layout) must not
    // attach itself to a different panel that happens to reuse the id.
    if (selectedPlacement == null) _selectedId = null;
    // The selected panel is drawn last so its controls are on top.
    final ordered = [
      for (final p in shown.placements)
        if (p.id != selectedPlacement?.id) p,
      ?selectedPlacement,
    ];

    return Stack(
      clipBehavior: Clip.none,
      children: [
        PanelStack(
          layout: shown,
          cellWidth: widget.cellWidth,
          cellHeight: widget.cellHeight,
          panelBuilder: widget.panelBuilder,
          interactive: false,
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _GridPainter(
                columns: shown.columns,
                rows: shown.rows,
              ),
            ),
          ),
        ),
        // Tapping outside every panel clears the selection.
        Positioned.fill(
          child: GestureDetector(
            key: const Key('panelEditorBackground'),
            behavior: HitTestBehavior.translucent,
            onTap: () => setState(() => _selectedId = null),
          ),
        ),
        for (final p in ordered)
          _frame(p, selected: p.id == selectedPlacement?.id),
      ],
    );
  }

  String _titleOf(PanelPlacement p) {
    if (p.kind == PanelKind.timer) {
      return timerTitle(
        ref.watch(timerNamesControllerProvider).value,
        p.number,
      );
    }
    if (p.kind.maxNumber != null) return '${p.kind.label}（${p.number}）';
    return p.kind.label;
  }

  Widget _frame(PanelPlacement p, {required bool selected}) {
    final title = _titleOf(p);
    final w = widget.cellWidth;
    final h = widget.cellHeight;
    return Positioned(
      key: ValueKey('panelFrame_${p.id}'),
      left: p.col * w,
      top: p.row * h,
      width: p.colSpan * w,
      height: p.rowSpan * h,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Semantics(
              label: '$titleパネル',
              selected: selected,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _selectedId = p.id),
                onPanStart: (_) => _startDrag(p.id, _Drag.move),
                onPanUpdate: _updateDrag,
                onPanEnd: (_) => _endDrag(),
                onPanCancel: _cancelDrag,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: selected
                        ? SessionTimerColors.amber.withValues(alpha: 0.12)
                        : SessionTimerColors.background.withValues(
                            alpha: 0.35,
                          ),
                    border: Border.all(
                      color: selected
                          ? SessionTimerColors.amber
                          : SessionTimerColors.muted,
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SessionTimerColors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (selected) ...[
            Positioned(
              top: 0,
              right: 0,
              child: _Control(
                key: const Key('panelDeleteButton'),
                icon: Icons.close,
                label: '$titleを削除',
                onTap: () => _remove(p.id),
              ),
            ),
            if (p.kind.hasSettings)
              Positioned(
                top: 0,
                right: _controlSize,
                child: _Control(
                  key: const Key('panelSettingsButton'),
                  icon: Icons.settings,
                  label: '$titleの設定',
                  onTap: () => showPanelSettings(context, p),
                ),
              ),
            Positioned(
              right: 0,
              bottom: 0,
              child: _Control(
                key: const Key('panelResizeHandle'),
                icon: Icons.south_east,
                label: '$titleの大きさをドラッグで変える',
                onPanStart: () => _startDrag(p.id, _Drag.resize),
                onPanUpdate: _updateDrag,
                onPanEnd: _endDrag,
                onPanCancel: _cancelDrag,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A round button on a selected panel: a tap target, or (given pan callbacks)
/// a drag handle.
class _Control extends StatelessWidget {
  const _Control({
    required this.icon,
    required this.label,
    this.onTap,
    this.onPanStart,
    this.onPanUpdate,
    this.onPanEnd,
    this.onPanCancel,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final VoidCallback? onPanStart;
  final GestureDragUpdateCallback? onPanUpdate;
  final VoidCallback? onPanEnd;
  final VoidCallback? onPanCancel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onPanStart: onPanStart == null ? null : (_) => onPanStart!(),
        onPanUpdate: onPanUpdate,
        onPanEnd: onPanEnd == null ? null : (_) => onPanEnd!(),
        onPanCancel: onPanCancel,
        child: SizedBox(
          width: _controlSize,
          height: _controlSize,
          child: Center(
            child: Container(
              width: 28,
              height: 28,
              decoration: const BoxDecoration(
                color: SessionTimerColors.amber,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 18,
                color: SessionTimerColors.background,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The faint cell grid shown while editing, so the snapping makes sense.
class _GridPainter extends CustomPainter {
  const _GridPainter({required this.columns, required this.rows});

  final int columns;
  final int rows;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = SessionTimerColors.line
      ..strokeWidth = 1;
    for (var c = 0; c <= columns; c++) {
      final x = size.width * c / columns;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var r = 0; r <= rows; r++) {
      final y = size.height * r / rows;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.columns != columns || old.rows != rows;
}
