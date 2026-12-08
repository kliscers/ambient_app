/// Immutable mixer state snapshot used by UI and state controllers.
library;

import 'ambient_track.dart';
import 'binaural_params.dart';
import 'preset.dart';

/// Playback lifecycle state synchronized with OS/headphone media controls.
enum PlaybackStatus { stopped, playing, paused }

/// Immutable snapshot of the complete app playback and configuration state.
class MixerState {
  const MixerState({
    required this.status,
    required this.binaural,
    required this.ambientVolumes,
    required this.masterVolume,
    required this.activePresetName,
    required this.isMinimalView,
    this.activePresetId,
    this.timerDuration,
    this.remainingTime,
    this.isFadingOut = false,
  });

  factory MixerState.initial() {
    final defaultPreset = kBuiltInPresets.firstWhere(
      (p) => p.id == 'study_flow',
      orElse: () => kBuiltInPresets.first,
    );
    return MixerState(
      status: PlaybackStatus.stopped,
      binaural: defaultPreset.binaural,
      ambientVolumes: Map<String, double>.unmodifiable(
        defaultPreset.ambientVolumes,
      ),
      masterVolume: 0.75,
      activePresetId: defaultPreset.id,
      activePresetName: defaultPreset.name,
      isMinimalView: false,
    );
  }

  final PlaybackStatus status;
  final BinauralParams binaural;
  final Map<String, double> ambientVolumes;
  final double masterVolume;
  final String? activePresetId;
  final String activePresetName;
  final Duration? timerDuration;
  final Duration? remainingTime;
  final bool isFadingOut;
  final bool isMinimalView;

  bool get isPlaying => status == PlaybackStatus.playing;
  bool get isPaused => status == PlaybackStatus.paused;
  bool get isStopped => status == PlaybackStatus.stopped;

  /// Returns true if at least one sound source has non-zero volume.
  bool get hasActiveSound {
    if (binaural.enabled && binaural.volume > 0) return true;
    return ambientVolumes.values.any((v) => v > 0);
  }

  /// Active ambient track names sorted in catalog order.
  List<String> get activeAmbientNames {
    return [
      for (final track in kAmbientTracks)
        if ((ambientVolumes[track.id] ?? 0) > 0) track.name,
    ];
  }

  /// Concise subtitle for minimal playing view and OS media notification.
  String get subtitleSummary {
    final parts = <String>[];
    if (binaural.enabled && binaural.volume > 0) {
      parts.add(
        '${binaural.beatHz.toStringAsFixed(1)} Hz ${binaural.band.label}',
      );
    }
    final ambients = activeAmbientNames;
    if (ambients.isNotEmpty) {
      if (ambients.length <= 2) {
        parts.add(ambients.join(' + '));
      } else {
        parts.add('${ambients.take(2).join(' + ')} +${ambients.length - 2}');
      }
    }
    if (parts.isEmpty) return 'No active layers';
    return parts.join(' · ');
  }

  double volumeForTrack(String trackId) => ambientVolumes[trackId] ?? 0.0;

  MixerState copyWith({
    PlaybackStatus? status,
    BinauralParams? binaural,
    Map<String, double>? ambientVolumes,
    double? masterVolume,
    String? activePresetId,
    bool clearActivePresetId = false,
    String? activePresetName,
    Duration? timerDuration,
    bool clearTimer = false,
    Duration? remainingTime,
    bool? isFadingOut,
    bool? isMinimalView,
  }) {
    return MixerState(
      status: status ?? this.status,
      binaural: binaural ?? this.binaural,
      ambientVolumes: ambientVolumes ?? this.ambientVolumes,
      masterVolume: (masterVolume ?? this.masterVolume).clamp(0.0, 1.0),
      activePresetId: clearActivePresetId
          ? null
          : (activePresetId ?? this.activePresetId),
      activePresetName: activePresetName ?? this.activePresetName,
      timerDuration: clearTimer ? null : (timerDuration ?? this.timerDuration),
      remainingTime: clearTimer ? null : (remainingTime ?? this.remainingTime),
      isFadingOut: isFadingOut ?? this.isFadingOut,
      isMinimalView: isMinimalView ?? this.isMinimalView,
    );
  }
}
