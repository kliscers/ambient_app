/// Non-web AudioEngine stub used on VM tests and as the extension point for Android.
///
/// When adding native Android playback in Phase 3, replace this implementation
/// (or add a dedicated `android_audio_engine.dart` conditional branch) using
/// `flutter_soloud` + `flutter_media_session` / `audio_service`.
library;

import '../domain/binaural_params.dart';
import 'audio_engine.dart';

/// Factory resolved via conditional imports in `audio_engine_factory.dart`.
AudioEngine createPlatformAudioEngine() => StubAudioEngine();

/// No-op [AudioEngine] implementation for non-web targets and headless tests.
class StubAudioEngine implements AudioEngine {
  @override
  Future<void> initialize() async {}

  @override
  void setMediaActionHandlers({
    required MediaActionCallback onPlay,
    required MediaActionCallback onPause,
    required MediaActionCallback onStop,
  }) {}

  @override
  Future<void> start({
    required BinauralParams binaural,
    required Map<String, double> ambientVolumes,
    required double masterVolume,
    required MediaMetadataInfo mediaMetadata,
  }) async {}

  @override
  Future<void> pause({
    Duration fadeOut = const Duration(milliseconds: 200),
  }) async {}

  @override
  Future<void> resume({
    required BinauralParams binaural,
    required Map<String, double> ambientVolumes,
    required double masterVolume,
    required MediaMetadataInfo mediaMetadata,
  }) async {}

  @override
  Future<void> stop({
    Duration fadeOut = const Duration(milliseconds: 200),
  }) async {}

  @override
  void updateBinaural(BinauralParams params) {}

  @override
  void updateAmbientVolume(String trackId, double volume) {}

  @override
  void updateMasterVolume(double volume) {}

  @override
  void updateMediaMetadata(MediaMetadataInfo metadata) {}

  @override
  Future<void> fadeOutAndStop(Duration duration) async {}

  @override
  Future<void> dispose() async {}
}
