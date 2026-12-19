import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:session_timer/core/theme/session_timer_theme.dart';
import 'package:session_timer/features/analog_clock/analog_clock_settings.dart';
import 'package:session_timer/features/analog_clock/dial_arcs.dart';

/// An arc to draw, and which thing it stands for (which decides its colour).
typedef SourceArc = ({DialSource source, DialArc arc});

/// Inner and outer edge of each ring, as fractions of the dial's radius. The
/// hour ring is innermost, the second ring outermost.
const _ringEdges = [0.16, 0.44, 0.72, 1.0];

/// Draws the dial: three rings, the arcs in them, the numbers and the hands.
class AnalogClockPainter extends CustomPainter {
  const AnalogClockPainter({
    required this.now,
    required this.arcs,
    required this.settings,
  });

  final DateTime now;

  /// Back to front.
  final List<SourceArc> arcs;
  final AnalogClockSettings settings;

  static double _angle(double turn) => -math.pi / 2 + turn * 2 * math.pi;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final half = size.shortestSide / 2;
    // Leave room outside the rings for the numbers.
    final radius = half * 0.82;

    _paintRings(canvas, center, radius);
    for (final item in arcs) {
      _paintArc(canvas, center, radius, item);
    }
    _paintNumbers(canvas, center, half * 0.92);
    _paintHands(canvas, center, radius);
  }

  void _paintRings(Canvas canvas, Offset center, double radius) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFF2A312E);
    for (final edge in _ringEdges) {
      canvas.drawCircle(center, radius * edge, paint);
    }
  }

  void _paintArc(Canvas canvas, Offset center, double radius, SourceArc item) {
    final style = settings.styleOf(item.source);
    final color = Color(style.color);
    final layerIndex = item.arc.layer.index;
    final inner = radius * _ringEdges[layerIndex];
    final outer = radius * _ringEdges[layerIndex + 1];
    final start = _angle(item.arc.start);
    final sweep = item.arc.sweep * 2 * math.pi;

    final path = Path()
      ..arcTo(
        Rect.fromCircle(center: center, radius: outer),
        start,
        sweep,
        true,
      )
      ..arcTo(
        Rect.fromCircle(center: center, radius: inner),
        start + sweep,
        -sweep,
        false,
      )
      ..close();
    if (style.filled) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.fill
          ..color = color.withValues(alpha: 0.6),
      );
    } else {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..color = color,
      );
    }
  }

  void _paintNumbers(Canvas canvas, Offset center, double distance) {
    for (var n = 1; n <= 12; n++) {
      final painter = TextPainter(
        text: TextSpan(
          text: '$n',
          style: const TextStyle(
            color: SessionTimerColors.muted,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final angle = _angle(n / 12);
      final at = center + Offset(math.cos(angle), math.sin(angle)) * distance;
      painter
        ..paint(canvas, at - Offset(painter.width / 2, painter.height / 2))
        ..dispose();
    }
  }

  void _paintHands(Canvas canvas, Offset center, double radius) {
    void hand(DialLayer layer, double length, double width, Color color) {
      final angle = _angle(dialPosition(now, layer));
      canvas.drawLine(
        center,
        center + Offset(math.cos(angle), math.sin(angle)) * radius * length,
        Paint()
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    }

    const gray = Color(0xFFB4BBB7);
    hand(DialLayer.hour, 0.40, 4, gray);
    hand(DialLayer.minute, 0.70, 3, gray);
    hand(DialLayer.second, 0.98, 2, SessionTimerColors.red);
    canvas.drawCircle(center, 4, Paint()..color = SessionTimerColors.red);
  }

  @override
  bool shouldRepaint(AnalogClockPainter old) =>
      old.now != now || old.settings != settings || !_sameArcs(old.arcs);

  bool _sameArcs(List<SourceArc> other) {
    if (other.length != arcs.length) return false;
    for (var i = 0; i < arcs.length; i++) {
      final a = arcs[i];
      final b = other[i];
      if (a.source != b.source ||
          a.arc.layer != b.arc.layer ||
          a.arc.start != b.arc.start ||
          a.arc.sweep != b.arc.sweep) {
        return false;
      }
    }
    return true;
  }
}
