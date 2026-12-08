/// Pure Dart catalog of mixable ambient soundscapes and colored noise layers.
library;

/// Category used to group layers in the ambient mixer UI.
enum AmbientCategory {
  nature(label: 'Nature'),
  noise(label: 'Colored Noise');

  const AmbientCategory({required this.label});

  final String label;
}

/// Stable identifiers for all built-in ambient and noise layers.
abstract final class AmbientTrackIds {
  static const String steadyRain = 'steady_rain';
  static const String distantThunder = 'distant_thunder';
  static const String oceanWaves = 'ocean_waves';
  static const String forestWind = 'forest_wind';
  static const String cracklingFireplace = 'crackling_fireplace';
  static const String whiteNoise = 'white_noise';
  static const String pinkNoise = 'pink_noise';
  static const String brownNoise = 'brown_noise';
}

/// Metadata describing a single ambient soundscape or procedural noise layer.
class AmbientTrack {
  const AmbientTrack({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.category,
    required this.licenseSummary,
    this.optionalAssetPath,
  });

  final String id;
  final String name;
  final String subtitle;
  final AmbientCategory category;
  final String licenseSummary;

  /// Optional path to a drop-in CC0 recorded loop (e.g., `assets/audio/steady_rain.m4a`).
  /// When absent, the audio engine renders an organic real-time procedural soundscape.
  final String? optionalAssetPath;
}

/// Starter catalog of 5 natural ambient layers + 3 colored noise layers.
const List<AmbientTrack> kAmbientTracks = [
  AmbientTrack(
    id: AmbientTrackIds.steadyRain,
    name: 'Steady Rain',
    subtitle: 'Soft continuous rainfall',
    category: AmbientCategory.nature,
    optionalAssetPath: 'assets/audio/steady_rain.m4a',
    licenseSummary: 'Built-in procedural soundscape (CC0 / MIT)',
  ),
  AmbientTrack(
    id: AmbientTrackIds.distantThunder,
    name: 'Distant Thunder',
    subtitle: 'Low rolling storm rumbles',
    category: AmbientCategory.nature,
    optionalAssetPath: 'assets/audio/distant_thunder.m4a',
    licenseSummary: 'Built-in procedural soundscape (CC0 / MIT)',
  ),
  AmbientTrack(
    id: AmbientTrackIds.oceanWaves,
    name: 'Ocean Waves',
    subtitle: 'Rhythmic coastal surf',
    category: AmbientCategory.nature,
    optionalAssetPath: 'assets/audio/ocean_waves.m4a',
    licenseSummary: 'Built-in procedural soundscape (CC0 / MIT)',
  ),
  AmbientTrack(
    id: AmbientTrackIds.forestWind,
    name: 'Forest Wind',
    subtitle: 'Gentle breeze through trees',
    category: AmbientCategory.nature,
    optionalAssetPath: 'assets/audio/forest_wind.m4a',
    licenseSummary: 'Built-in procedural soundscape (CC0 / MIT)',
  ),
  AmbientTrack(
    id: AmbientTrackIds.cracklingFireplace,
    name: 'Fireplace',
    subtitle: 'Warm hearth & soft crackles',
    category: AmbientCategory.nature,
    optionalAssetPath: 'assets/audio/crackling_fireplace.m4a',
    licenseSummary: 'Built-in procedural soundscape (CC0 / MIT)',
  ),
  AmbientTrack(
    id: AmbientTrackIds.whiteNoise,
    name: 'White Noise',
    subtitle: 'Balanced full-spectrum masking',
    category: AmbientCategory.noise,
    licenseSummary: 'Synthesized in real time via Dart DSP (0 KB)',
  ),
  AmbientTrack(
    id: AmbientTrackIds.pinkNoise,
    name: 'Pink Noise',
    subtitle: 'Softer 1/f natural frequency slope',
    category: AmbientCategory.noise,
    licenseSummary: 'Synthesized via Paul Kellet filter (0 KB)',
  ),
  AmbientTrack(
    id: AmbientTrackIds.brownNoise,
    name: 'Brown Noise',
    subtitle: 'Deep low-frequency rumble for focus',
    category: AmbientCategory.noise,
    licenseSummary: 'Synthesized via leaky integrator (0 KB)',
  ),
];

/// Looks up an [AmbientTrack] by [id], or returns `null` if unknown.
AmbientTrack? findAmbientTrack(String id) {
  for (final track in kAmbientTracks) {
    if (track.id == id) return track;
  }
  return null;
}
