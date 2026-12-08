/// Platform-agnostic audio engine contract shared across Web and future Android builds.
library;

import '../domain/binaural_params.dart';

/// Metadata displayed in OS media notifications and hardware headset controls.
class MediaMetadataInfo {
  const MediaMetadataInfo({
    required this.title,
    required this.subtitle,
    this.artist = 'Ambient App',
  });

  final String title;
  final String subtitle;
  final String artist;
}

/// Callback signature for hardware/OS media button commands.
typedef MediaActionCallback = void Function();

/// Abstract audio backend isolating platform audio APIs from domain and UI code.
abstract class AudioEngine {
  /// Prepares the engine without starting audio playback.
  Future<void> initialize();

  /// Registers callbacks invoked when the user presses headphone play/pause
  /// buttons or OS lock-screen/shelf media controls.
  void setMediaActionHandlers({
    required MediaActionCallback onPlay,
    required MediaActionCallback onPause,
    required MediaActionCallback onStop,
  });

  /// Starts playback from a stopped state with a smooth fade-in.
  Future<void> start({
    required BinauralParams binaural,
    required Map<String, double> ambientVolumes,
    required double masterVolume,
    required MediaMetadataInfo mediaMetadata,
  });

  /// Pauses playback cleanly while keeping OS media session resumable via headphones.
  Future<void> pause({Duration fadeOut = const Duration(milliseconds: 200)});

  /// Resumes playback from a paused state with a smooth fade-in.
  Future<void> resume({
    required BinauralParams binaural,
    required Map<String, double> ambientVolumes,
    required double masterVolume,
    required MediaMetadataInfo mediaMetadata,
  });

  /// Stops playback completely and releases active sound sources.
  Future<void> stop({Duration fadeOut = const Duration(milliseconds: 200)});

  /// Smoothly updates binaural frequencies and gain in real time.
  void updateBinaural(BinauralParams params);

  /// Smoothly updates a single ambient layer's volume in `[0.0, 1.0]`.
  void updateAmbientVolume(String trackId, double volume);

  /// Smoothly updates the master output volume in `[0.0, 1.0]`.
  void updateMasterVolume(double volume);

  /// Updates OS media notification metadata while playing or paused.
  void updateMediaMetadata(MediaMetadataInfo metadata);

  /// Ramps master output smoothly to silence over [duration], then stops playback.
  Future<void> fadeOutAndStop(Duration duration);

  /// Releases all underlying audio resources.
  Future<void> dispose();
}
