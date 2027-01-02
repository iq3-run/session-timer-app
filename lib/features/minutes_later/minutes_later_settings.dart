const minMinutesLater = 1;
const maxMinutesLater = 720;
const defaultMinutesLater = 10;

/// How many "○分後の時刻" panels there can be, numbered from 1.
const maxMinutesLaterPanels = 3;

/// Quick picks shown next to the stepper.
const minutesLaterPresets = [15, 30, 60, 90];

/// How many minutes holding the +1/−1 button steps at a time.
const minutesLaterHoldStep = 5;

/// How often a held +1/−1 button repeats its step.
const minutesLaterHoldInterval = Duration(milliseconds: 150);

/// What one "○分後の時刻" panel is set to: how many minutes ahead, and
/// whether the result is rounded up to a multiple of five minutes.
class MinutesLaterSettings {
  const MinutesLaterSettings({
    this.minutes = defaultMinutesLater,
    this.roundUpToFive = false,
  });

  /// Null for anything that isn't a map of the right types or whose minutes
  /// is outside [minMinutesLater]..[maxMinutesLater].
  static MinutesLaterSettings? tryFromJson(Map<String, dynamic> json) {
    final minutes = json['minutes'];
    final roundUp = json['roundUpToFive'];
    if (minutes is! int || roundUp is! bool) return null;
    if (minutes < minMinutesLater || minutes > maxMinutesLater) return null;
    return MinutesLaterSettings(minutes: minutes, roundUpToFive: roundUp);
  }

  final int minutes;
  final bool roundUpToFive;

  MinutesLaterSettings copyWith({int? minutes, bool? roundUpToFive}) =>
      MinutesLaterSettings(
        minutes: (minutes ?? this.minutes).clamp(
          minMinutesLater,
          maxMinutesLater,
        ),
        roundUpToFive: roundUpToFive ?? this.roundUpToFive,
      );

  Map<String, dynamic> toJson() => {
    'minutes': minutes,
    'roundUpToFive': roundUpToFive,
  };
}
