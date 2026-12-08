/// Pure Dart domain models and frequency calculations for binaural beat synthesis.
library;

/// Standard brainwave frequency bands associated with binaural beat rates.
enum BrainwaveBand {
  delta(
    label: 'Delta',
    rangeLabel: '< 4 Hz',
    summary: 'Deep sleep and physical restoration',
  ),
  theta(
    label: 'Theta',
    rangeLabel: '4–8 Hz',
    summary: 'Meditation, visualization, and creative drift',
  ),
  alpha(
    label: 'Alpha',
    rangeLabel: '8–13 Hz',
    summary: 'Calm focus, relaxed awareness, and study flow',
  ),
  beta(
    label: 'Beta',
    rangeLabel: '13–30 Hz',
    summary: 'Alertness, problem-solving, and deep work',
  ),
  gamma(
    label: 'Gamma',
    rangeLabel: '> 30 Hz',
    summary: 'High-intensity cognition and peak focus',
  );

  const BrainwaveBand({
    required this.label,
    required this.rangeLabel,
    required this.summary,
  });

  final String label;
  final String rangeLabel;
  final String summary;

  /// Classifies a binaural beat frequency (in Hz) into its brainwave band.
  static BrainwaveBand fromBeatFrequency(double beatHz) {
    if (beatHz < 4.0) return BrainwaveBand.delta;
    if (beatHz < 8.0) return BrainwaveBand.theta;
    if (beatHz < 13.0) return BrainwaveBand.alpha;
    if (beatHz < 30.0) return BrainwaveBand.beta;
    return BrainwaveBand.gamma;
  }
}

/// Configuration for the stereo binaural beat synthesizer.
///
/// Uses symmetric frequency splitting around [carrierHz] so that perceived pitch
/// stays stable when adjusting [beatHz]:
///   leftHz  = carrierHz - beatHz / 2
///   rightHz = carrierHz + beatHz / 2
class BinauralParams {
  const BinauralParams({
    this.enabled = true,
    this.carrierHz = defaultCarrierHz,
    this.beatHz = defaultBeatHz,
    this.volume = defaultVolume,
  });

  static const double minCarrierHz = 100.0;
  static const double maxCarrierHz = 500.0;
  static const double defaultCarrierHz = 200.0;

  static const double minBeatHz = 0.5;
  static const double maxBeatHz = 50.0;
  static const double defaultBeatHz = 8.0;

  static const double defaultVolume = 0.35;

  final bool enabled;
  final double carrierHz;
  final double beatHz;
  final double volume;

  /// Pure sine frequency sent exclusively to the left channel.
  double get leftHz => carrierHz - (beatHz / 2.0);

  /// Pure sine frequency sent exclusively to the right channel.
  double get rightHz => carrierHz + (beatHz / 2.0);

  /// Brainwave band corresponding to [beatHz].
  BrainwaveBand get band => BrainwaveBand.fromBeatFrequency(beatHz);

  /// Returns a clamped copy ensuring all values stay within safe acoustic bounds.
  BinauralParams copyWith({
    bool? enabled,
    double? carrierHz,
    double? beatHz,
    double? volume,
  }) {
    return BinauralParams(
      enabled: enabled ?? this.enabled,
      carrierHz: (carrierHz ?? this.carrierHz).clamp(
        minCarrierHz,
        maxCarrierHz,
      ),
      beatHz: (beatHz ?? this.beatHz).clamp(minBeatHz, maxBeatHz),
      volume: (volume ?? this.volume).clamp(0.0, 1.0),
    );
  }

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'carrierHz': carrierHz,
    'beatHz': beatHz,
    'volume': volume,
  };

  factory BinauralParams.fromJson(Map<String, Object?> json) {
    final enabled = json['enabled'] is bool ? json['enabled']! as bool : true;
    final carrier = (json['carrierHz'] as num?)?.toDouble() ?? defaultCarrierHz;
    final beat = (json['beatHz'] as num?)?.toDouble() ?? defaultBeatHz;
    final volume = (json['volume'] as num?)?.toDouble() ?? defaultVolume;
    return BinauralParams(
      enabled: enabled,
      carrierHz: carrier.clamp(minCarrierHz, maxCarrierHz),
      beatHz: beat.clamp(minBeatHz, maxBeatHz),
      volume: volume.clamp(0.0, 1.0),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is BinauralParams &&
        other.enabled == enabled &&
        other.carrierHz == carrierHz &&
        other.beatHz == beatHz &&
        other.volume == volume;
  }

  @override
  int get hashCode => Object.hash(enabled, carrierHz, beatHz, volume);

  @override
  String toString() =>
      'BinauralParams(enabled: $enabled, carrierHz: $carrierHz, '
      'beatHz: $beatHz, volume: $volume)';
}
