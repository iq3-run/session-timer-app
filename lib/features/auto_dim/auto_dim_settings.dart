/// Seconds without any touch or flash before the screen dims.
const defaultAutoDimDelaySeconds = 15;

/// How long before a flash starts the screen is brightened again.
const defaultAutoDimLeadSeconds = 5;

const minAutoDimDelaySeconds = 3;
const maxAutoDimDelaySeconds = 600;
const minAutoDimLeadSeconds = 0;
const maxAutoDimLeadSeconds = 120;

/// App brightness (0–1) while dimmed. Fixed for now.
const dimmedBrightness = 0.1;

/// The user's auto-dim ("自動で暗くする") settings.
class AutoDimSettings {
  const AutoDimSettings({
    this.enabled = false,
    this.delaySeconds = defaultAutoDimDelaySeconds,
    this.leadSeconds = defaultAutoDimLeadSeconds,
  });

  /// Each field falls back to its default when missing or out of range, so
  /// one bad value can't discard the others.
  factory AutoDimSettings.fromJson(Map<String, dynamic> json) {
    final enabled = json['enabled'];
    final delay = json['delaySeconds'];
    final lead = json['leadSeconds'];
    return AutoDimSettings(
      enabled: enabled is bool && enabled,
      delaySeconds:
          delay is int &&
              delay >= minAutoDimDelaySeconds &&
              delay <= maxAutoDimDelaySeconds
          ? delay
          : defaultAutoDimDelaySeconds,
      leadSeconds:
          lead is int &&
              lead >= minAutoDimLeadSeconds &&
              lead <= maxAutoDimLeadSeconds
          ? lead
          : defaultAutoDimLeadSeconds,
    );
  }

  final bool enabled;
  final int delaySeconds;
  final int leadSeconds;

  AutoDimSettings copyWith({
    bool? enabled,
    int? delaySeconds,
    int? leadSeconds,
  }) => AutoDimSettings(
    enabled: enabled ?? this.enabled,
    delaySeconds: delaySeconds ?? this.delaySeconds,
    leadSeconds: leadSeconds ?? this.leadSeconds,
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'delaySeconds': delaySeconds,
    'leadSeconds': leadSeconds,
  };
}
