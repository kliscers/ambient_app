/// Pure Dart preset models and curated built-in presets for binaural & ambient mixes.
library;

import 'ambient_track.dart';
import 'binaural_params.dart';

/// A named mix combining binaural beat parameters with ambient layer volumes.
class AppPreset {
  const AppPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.binaural,
    required this.ambientVolumes,
    this.isBuiltIn = false,
  });

  final String id;
  final String name;
  final String description;
  final BinauralParams binaural;

  /// Map of [AmbientTrack.id] -> volume in `[0.0, 1.0]`.
  final Map<String, double> ambientVolumes;
  final bool isBuiltIn;

  /// Whether this preset focuses purely on ambient soundscapes without beats.
  bool get isPureAmbient => !binaural.enabled;

  AppPreset copyWith({
    String? id,
    String? name,
    String? description,
    BinauralParams? binaural,
    Map<String, double>? ambientVolumes,
    bool? isBuiltIn,
  }) {
    return AppPreset(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      binaural: binaural ?? this.binaural,
      ambientVolumes: ambientVolumes ?? this.ambientVolumes,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'binaural': binaural.toJson(),
    'ambientVolumes': ambientVolumes,
    'isBuiltIn': isBuiltIn,
  };

  factory AppPreset.fromJson(Map<String, Object?> json) {
    final rawBinaural = json['binaural'];
    final binaural = rawBinaural is Map
        ? BinauralParams.fromJson(Map<String, Object?>.from(rawBinaural))
        : const BinauralParams();

    final rawAmbient = json['ambientVolumes'];
    final ambientVolumes = <String, double>{};
    if (rawAmbient is Map) {
      for (final entry in rawAmbient.entries) {
        final key = entry.key.toString();
        final value = (entry.value as num?)?.toDouble();
        if (value != null) {
          ambientVolumes[key] = value.clamp(0.0, 1.0);
        }
      }
    }

    return AppPreset(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?)?.trim().isNotEmpty == true
          ? (json['name']! as String).trim()
          : 'Custom Mix',
      description: (json['description'] as String?) ?? '',
      binaural: binaural,
      ambientVolumes: Map.unmodifiable(ambientVolumes),
      isBuiltIn: json['isBuiltIn'] is bool ? json['isBuiltIn']! as bool : false,
    );
  }

  @override
  bool operator ==(Object other) {
    if (other is! AppPreset) return false;
    if (other.id != id ||
        other.name != name ||
        other.description != description ||
        other.binaural != binaural ||
        other.isBuiltIn != isBuiltIn ||
        other.ambientVolumes.length != ambientVolumes.length) {
      return false;
    }
    for (final entry in ambientVolumes.entries) {
      if (other.ambientVolumes[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    description,
    binaural,
    isBuiltIn,
    Object.hashAllUnordered(
      ambientVolumes.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}

/// Curated built-in presets defined in the PRD (7 brainwave + 3 pure ambient).
const List<AppPreset> kBuiltInPresets = [
  AppPreset(
    id: 'deep_sleep',
    name: 'Deep Sleep',
    description: 'Slow Delta beat with gentle rain for sleep routines.',
    binaural: BinauralParams(
      enabled: true,
      carrierHz: 180.0,
      beatHz: 2.5,
      volume: 0.30,
    ),
    ambientVolumes: {AmbientTrackIds.steadyRain: 0.45},
    isBuiltIn: true,
  ),
  AppPreset(
    id: 'restorative_drift',
    name: 'Restorative Drift',
    description: 'Dreamy Delta/Theta border paired with ocean waves.',
    binaural: BinauralParams(
      enabled: true,
      carrierHz: 200.0,
      beatHz: 4.0,
      volume: 0.32,
    ),
    ambientVolumes: {AmbientTrackIds.oceanWaves: 0.50},
    isBuiltIn: true,
  ),
  AppPreset(
    id: 'deep_meditation',
    name: 'Deep Meditation',
    description: 'Theta zone for meditation, visualization, and creative flow.',
    binaural: BinauralParams(
      enabled: true,
      carrierHz: 200.0,
      beatHz: 6.0,
      volume: 0.35,
    ),
    ambientVolumes: {
      AmbientTrackIds.steadyRain: 0.35,
      AmbientTrackIds.forestWind: 0.25,
    },
    isBuiltIn: true,
  ),
  AppPreset(
    id: 'calm_unwind',
    name: 'Calm Unwind',
    description: 'Gentle relaxation without drifting too close to sleep.',
    binaural: BinauralParams(
      enabled: true,
      carrierHz: 200.0,
      beatHz: 7.5,
      volume: 0.32,
    ),
    ambientVolumes: {AmbientTrackIds.cracklingFireplace: 0.45},
    isBuiltIn: true,
  ),
  AppPreset(
    id: 'study_flow',
    name: 'Study Flow',
    description: 'Alpha focus and calm awareness for reading or studying.',
    binaural: BinauralParams(
      enabled: true,
      carrierHz: 200.0,
      beatHz: 10.0,
      volume: 0.35,
    ),
    ambientVolumes: {
      AmbientTrackIds.steadyRain: 0.40,
      AmbientTrackIds.pinkNoise: 0.20,
    },
    isBuiltIn: true,
  ),
  AppPreset(
    id: 'focus_zone',
    name: 'Focus Zone',
    description: 'Alert Beta concentration with warm brown noise masking.',
    binaural: BinauralParams(
      enabled: true,
      carrierHz: 220.0,
      beatHz: 16.0,
      volume: 0.32,
    ),
    ambientVolumes: {AmbientTrackIds.brownNoise: 0.35},
    isBuiltIn: true,
  ),
  AppPreset(
    id: 'peak_cognition',
    name: 'Peak Cognition',
    description: 'Fast Gamma beat for intense focus (keep volume gentle).',
    binaural: BinauralParams(
      enabled: true,
      carrierHz: 250.0,
      beatHz: 40.0,
      volume: 0.22,
    ),
    ambientVolumes: {AmbientTrackIds.pinkNoise: 0.20},
    isBuiltIn: true,
  ),
  AppPreset(
    id: 'rainy_mood',
    name: 'Rainy Mood',
    description: 'Classic steady rain and distant thunder without beats.',
    binaural: BinauralParams(enabled: false, volume: 0.0),
    ambientVolumes: {
      AmbientTrackIds.steadyRain: 0.70,
      AmbientTrackIds.distantThunder: 0.35,
    },
    isBuiltIn: true,
  ),
  AppPreset(
    id: 'coastal_surf',
    name: 'Coastal Surf',
    description: 'Pure shoreline waves with a light coastal breeze.',
    binaural: BinauralParams(enabled: false, volume: 0.0),
    ambientVolumes: {
      AmbientTrackIds.oceanWaves: 0.70,
      AmbientTrackIds.forestWind: 0.25,
    },
    isBuiltIn: true,
  ),
  AppPreset(
    id: 'cozy_cabin',
    name: 'Cozy Cabin',
    description: 'Rain outside paired with a warm crackling fireplace.',
    binaural: BinauralParams(enabled: false, volume: 0.0),
    ambientVolumes: {
      AmbientTrackIds.steadyRain: 0.50,
      AmbientTrackIds.cracklingFireplace: 0.55,
    },
    isBuiltIn: true,
  ),
];
