import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/clock/duration_format.dart';
import 'package:session_timer/core/clock/now_provider.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/completion/completion_time_controller.dart';
import 'package:session_timer/features/flash/flash_points_controller.dart';
import 'package:session_timer/features/flash/flash_queue_controller.dart';

/// The most chips shown at once. A narrower row shows fewer: see
/// [flashChipsThatFit].
const _visibleChipCount = 3;
const _idleRevertDelay = Duration(seconds: 5);

/// How many chips (1 to [maxCount]) fit in [available] pixels when each is
/// [chipWidth] wide and [reserved] pixels go to the paging marks at the ends.
/// At least one is always shown, even when it does not fully fit: showing
/// nothing would hide the flash points altogether.
int flashChipsThatFit({
  required double available,
  required double chipWidth,
  required double reserved,
  int maxCount = _visibleChipCount,
}) {
  if (!available.isFinite) return maxCount;
  final fits = ((available - reserved) / chipWidth).floor();
  return fits.clamp(1, maxCount);
}

List<int> _sortDescending(List<int> minutes) =>
    [...minutes]..sort((a, b) => b.compareTo(a));

/// 完了◯分前 flash points, shown 3 at a time with swipe paging that reverts
/// to the default (next-to-fire) window after 5s idle (spec 3-4節).
class FlashPointsChipRow extends ConsumerStatefulWidget {
  const FlashPointsChipRow({super.key});

  @override
  ConsumerState<FlashPointsChipRow> createState() => _FlashPointsChipRowState();
}

class _FlashPointsChipRowState extends ConsumerState<FlashPointsChipRow> {
  int? _windowStart;
  Timer? _idleTimer;

  @override
  void dispose() {
    _idleTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final target = ref
        .watch(completionTimeControllerProvider)
        .value
        ?.targetTime;
    final flashPoints =
        ref.watch(flashPointsControllerProvider).value ?? const [];
    final sortedPoints = _sortDescending([
      for (final p in flashPoints)
        if (p.flashEnabled) p.minutes,
    ]);
    if (target == null || sortedPoints.isEmpty) return const SizedBox.shrink();

    final now = watchNow(ref);
    final firedIds = ref.watch(flashQueueControllerProvider).firedIds;
    final targetEpochMs = target.millisecondsSinceEpoch;
    return LayoutBuilder(
      builder: (context, constraints) {
        final count = flashChipsThatFit(
          available: constraints.maxWidth,
          chipWidth: _widestChipWidth(
            context,
            sortedPoints,
            target: target,
            now: now,
            firedIds: firedIds,
          ),
          reserved: 2 * _pagingMarkWidth(context),
        );
        // Reclamped on every build, not just when _onSwipe sets it — the
        // settings sheet can shrink the point list out from under an active
        // custom window at any time, and a stale out-of-range _windowStart
        // would otherwise render zero chips until the 5s idle revert fires.
        // The same goes for the row getting narrower (a rotation).
        final windowStart =
            (_windowStart ??
                    _defaultWindowStart(
                      sortedPoints,
                      targetEpochMs,
                      firedIds,
                      count,
                    ))
                .clamp(0, _maxWindowStart(sortedPoints, count));
        return GestureDetector(
          onHorizontalDragEnd: (details) =>
              _onSwipe(details, sortedPoints, windowStart, count),
          child: _ChipRowContent(
            sortedPoints: sortedPoints,
            target: target,
            now: now,
            firedIds: firedIds,
            windowStart: windowStart,
            visibleCount: count,
          ),
        );
      },
    );
  }

  int _defaultWindowStart(
    List<int> sortedPoints,
    int targetEpochMs,
    Set<String> firedIds,
    int count,
  ) {
    final firstPending = sortedPoints.indexWhere(
      (m) => !firedIds.contains('completion:$targetEpochMs:$m'),
    );
    final maxStart = _maxWindowStart(sortedPoints, count);
    if (firstPending == -1) return maxStart;
    return firstPending.clamp(0, maxStart);
  }

  void _onSwipe(
    DragEndDetails details,
    List<int> sortedPoints,
    int currentWindowStart,
    int count,
  ) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity == 0) return;

    final maxStart = _maxWindowStart(sortedPoints, count);
    final step = velocity < 0 ? count : -count;
    setState(
      () => _windowStart = (currentWindowStart + step).clamp(0, maxStart),
    );

    _idleTimer?.cancel();
    _idleTimer = Timer(_idleRevertDelay, () {
      if (mounted) setState(() => _windowStart = null);
    });
  }

  int _maxWindowStart(List<int> sortedPoints, int count) =>
      sortedPoints.length > count ? sortedPoints.length - count : 0;
}

String _chipLabelText(int minutesBefore) => '残$minutesBefore分フラッシュ';

const _chipLabelStyle = TextStyle(fontSize: 11);
const _chipValueStyle = TextStyle(fontSize: 12, fontWeight: FontWeight.w600);

// Everything around a chip's text: padding 8 + 8, border 1 + 1, margin 3 + 3.
const _chipExtraWidth = 24.0;

/// What a chip counts down: the time left until [minutesBefore] minutes
/// before [target], never below zero.
Duration _remainingUntil(DateTime target, DateTime now, int minutesBefore) {
  final instant = target.subtract(Duration(minutes: minutesBefore));
  return instant.isBefore(now) ? Duration.zero : instant.difference(now);
}

String _chipValueText(bool fired, Duration remaining) =>
    fired ? '済' : formatCountdown(remaining);

/// The width of the widest chip, measuring the texts the chips really show
/// (their labels and countdowns, with the real font and text scale), so the
/// count of chips that fit is right on a device. A countdown can be long
/// when the completion time is days away.
double _widestChipWidth(
  BuildContext context,
  List<int> sortedPoints, {
  required DateTime target,
  required DateTime now,
  required Set<String> firedIds,
}) {
  final base = DefaultTextStyle.of(context).style;
  final scaler = MediaQuery.textScalerOf(context);
  final targetEpochMs = target.millisecondsSinceEpoch;
  double measure(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: base.merge(style)),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  var widest = 0.0;
  for (final m in sortedPoints) {
    final fired = firedIds.contains('completion:$targetEpochMs:$m');
    widest = math.max(
      widest,
      math.max(
        measure(_chipLabelText(m), _chipLabelStyle),
        measure(
          _chipValueText(fired, _remainingUntil(target, now, m)),
          _chipValueStyle,
        ),
      ),
    );
  }
  return widest.ceilToDouble() + _chipExtraWidth;
}

/// The width one paging mark ("…" or the empty spacer) takes at an end.
double _pagingMarkWidth(BuildContext context) {
  final painter = TextPainter(
    text: TextSpan(text: '…', style: DefaultTextStyle.of(context).style),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  // The mark has 2 of padding on each side; the empty spacer is 12 wide.
  return math.max(12, width + 4).ceilToDouble();
}

class _ChipRowContent extends StatelessWidget {
  const _ChipRowContent({
    required this.sortedPoints,
    required this.target,
    required this.now,
    required this.firedIds,
    required this.windowStart,
    required this.visibleCount,
  });

  final List<int> sortedPoints;
  final DateTime target;
  final DateTime now;
  final Set<String> firedIds;
  final int windowStart;
  final int visibleCount;

  @override
  Widget build(BuildContext context) {
    final targetEpochMs = target.millisecondsSinceEpoch;
    final visible = sortedPoints.skip(windowStart).take(visibleCount);

    // scaleDown: with a big text scale one chip alone can be wider than the
    // row, and it then shrinks to fit instead of overflowing. Otherwise the
    // row is not scaled.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Ellipsis(visible: windowStart > 0),
          for (final m in visible)
            _FlashPointChip(
              minutesBefore: m,
              target: target,
              now: now,
              fired: firedIds.contains('completion:$targetEpochMs:$m'),
            ),
          _Ellipsis(visible: windowStart + visibleCount < sortedPoints.length),
        ],
      ),
    );
  }
}

class _Ellipsis extends StatelessWidget {
  const _Ellipsis({required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox(width: 12);
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 2),
      child: Text('…', style: TextStyle(color: SessionTimerColors.muted)),
    );
  }
}

class _FlashPointChip extends StatelessWidget {
  const _FlashPointChip({
    required this.minutesBefore,
    required this.target,
    required this.now,
    required this.fired,
  });

  final int minutesBefore;
  final DateTime target;
  final DateTime now;
  final bool fired;

  @override
  Widget build(BuildContext context) {
    final remaining = _remainingUntil(target, now, minutesBefore);
    final color = fired ? SessionTimerColors.red : SessionTimerColors.muted;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 3),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _chipLabelText(minutesBefore),
            style: _chipLabelStyle.copyWith(color: color),
          ),
          Text(
            _chipValueText(fired, remaining),
            style: _chipValueStyle.copyWith(
              color: fired ? SessionTimerColors.red : SessionTimerColors.white,
            ),
          ),
        ],
      ),
    );
  }
}
