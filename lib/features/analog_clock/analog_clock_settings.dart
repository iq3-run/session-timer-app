import 'package:session_timer/features/analog_clock/dial_arcs.dart';

/// The colours offered for the arcs (ARGB), in the order they are shown.
const analogClockPalette = <int>[
  0xFF34C759,
  0xFF0A84FF,
  0xFFFFB000,
  0xFFFF3B30,
  0xFFAF52DE,
  0xFF32ADE6,
  0xFFFF2D92,
  0xFFE9EDE9,
];

/// What each palette colour is called, for screen readers.
const analogClockColorNames = <int, String>{
  0xFF34C759: '緑',
  0xFF0A84FF: '青',
  0xFFFFB000: '琥珀',
  0xFFFF3B30: '赤',
  0xFFAF52DE: '紫',
  0xFF32ADE6: '水色',
  0xFFFF2D92: 'ピンク',
  0xFFE9EDE9: '白',
};

/// How one thing (the completion time, the timer, the stopwatch) is drawn on
/// the dial: [filled] paints the arc, otherwise only its outline is drawn.
class DialSourceStyle {
  const DialSourceStyle({required this.color, this.filled = true});

  /// Null for anything that isn't a map of the right types.
  static DialSourceStyle? tryFromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final color = json['color'];
    final filled = json['filled'];
    if (color is! int || filled is! bool) return null;
    if (color < 0 || color > 0xFFFFFFFF) return null;
    // Always opaque: a stored alpha of 0 would make the arc invisible.
    return DialSourceStyle(color: color | 0xFF000000, filled: filled);
  }

  final int color;
  final bool filled;

  DialSourceStyle copyWith({int? color, bool? filled}) => DialSourceStyle(
    color: color ?? this.color,
    filled: filled ?? this.filled,
  );

  Map<String, dynamic> toJson() => {'color': color, 'filled': filled};
}

/// The analog clock's settings. [enabled] switches the default screen layout
/// to one with the analog dial in place of the digital clock; the styles say
/// how the dial draws each [DialSource].
class AnalogClockSettings {
  const AnalogClockSettings({
    this.enabled = false,
    this.completion = const DialSourceStyle(color: 0xFF34C759),
    this.stopwatch = const DialSourceStyle(color: 0xFF0A84FF),
    this.timer = const DialSourceStyle(color: 0xFF34C759),
  });

  /// Reads what is valid and falls back to the default for each field that
  /// is missing or malformed, so one bad value doesn't lose the rest.
  factory AnalogClockSettings.fromJson(Map<String, dynamic> json) {
    const defaults = AnalogClockSettings();
    final enabled = json['enabled'];
    return AnalogClockSettings(
      enabled: enabled is bool ? enabled : defaults.enabled,
      completion:
          DialSourceStyle.tryFromJson(json['completion']) ??
          defaults.completion,
      stopwatch:
          DialSourceStyle.tryFromJson(json['stopwatch']) ?? defaults.stopwatch,
      timer: DialSourceStyle.tryFromJson(json['timer']) ?? defaults.timer,
    );
  }

  final bool enabled;
  final DialSourceStyle completion;
  final DialSourceStyle stopwatch;
  final DialSourceStyle timer;

  DialSourceStyle styleOf(DialSource source) => switch (source) {
    DialSource.completion => completion,
    DialSource.stopwatch => stopwatch,
    DialSource.timer => timer,
  };

  AnalogClockSettings copyWith({bool? enabled}) => AnalogClockSettings(
    enabled: enabled ?? this.enabled,
    completion: completion,
    stopwatch: stopwatch,
    timer: timer,
  );

  AnalogClockSettings withStyle(DialSource source, DialSourceStyle style) =>
      AnalogClockSettings(
        enabled: enabled,
        completion: source == DialSource.completion ? style : completion,
        stopwatch: source == DialSource.stopwatch ? style : stopwatch,
        timer: source == DialSource.timer ? style : timer,
      );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'completion': completion.toJson(),
    'stopwatch': stopwatch.toJson(),
    'timer': timer.toJson(),
  };
}
