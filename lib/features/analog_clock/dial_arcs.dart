/// The three rings of the analog dial, from the centre out: the hour ring
/// goes round once in 12 hours, the minute ring in an hour, the second ring
/// in a minute.
enum DialLayer {
  hour(Duration(hours: 12)),
  minute(Duration(hours: 1)),
  second(Duration(minutes: 1));

  const DialLayer(this.period);

  /// How long one full turn of the ring is.
  final Duration period;
}

/// What the dial shows a span for. Listed in the order they are drawn, back
/// to front.
enum DialSource { completion, stopwatch, timer }

/// A stretch of one ring, as fractions of a full turn measured clockwise from
/// 12 o'clock: it starts at [start] (0 ≤ start < 1) and covers [sweep]
/// (0 < sweep ≤ 1).
class DialArc {
  const DialArc({
    required this.layer,
    required this.start,
    required this.sweep,
  });

  final DialLayer layer;
  final double start;
  final double sweep;
}

/// Where [time] falls on [layer], as a fraction of a turn from 12 o'clock.
double dialPosition(DateTime time, DialLayer layer) {
  final seconds =
      time.second + time.millisecond / 1000 + time.microsecond / 1000000;
  return switch (layer) {
    DialLayer.hour =>
      (((time.hour % 12) * 60 + time.minute) * 60 + seconds) / 43200,
    DialLayer.minute => (time.minute * 60 + seconds) / 3600,
    DialLayer.second => seconds / 60,
  };
}

/// The arcs that show a stretch of time [span] on the dial at [now].
///
/// A [remaining] span runs from now forward (to the time something ends); an
/// elapsed one (not [remaining]) runs from [span] ago up to now. The hour
/// ring always shows it; the minute ring joins in once it is shorter than an
/// hour, and the second ring once it is shorter than a minute — so a long
/// span is only drawn coarsely, and the closer it gets, the finer the rings
/// that show it. Nothing for a span that is zero or negative.
List<DialArc> dialArcs({
  required DateTime now,
  required Duration span,
  required bool remaining,
}) {
  if (span <= Duration.zero) return const [];
  final arcs = <DialArc>[];
  for (final layer in DialLayer.values) {
    final shorter = switch (layer) {
      DialLayer.hour => true,
      DialLayer.minute => span < const Duration(hours: 1),
      DialLayer.second => span < const Duration(minutes: 1),
    };
    if (!shorter) continue;
    final sweep = (span.inMicroseconds / layer.period.inMicroseconds).clamp(
      0.0,
      1.0,
    );
    final here = dialPosition(now, layer);
    // `%` can give exactly 1.0 for a tiny negative input; that is 0.
    final wrapped = (here - sweep) % 1.0;
    final start = remaining ? here : (wrapped >= 1 ? 0.0 : wrapped);
    arcs.add(DialArc(layer: layer, start: start, sweep: sweep));
  }
  return arcs;
}
