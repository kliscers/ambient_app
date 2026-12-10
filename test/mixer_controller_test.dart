import 'package:ambient_app/audio/audio_engine.dart';
import 'package:ambient_app/domain/ambient_track.dart';
import 'package:ambient_app/domain/binaural_params.dart';
import 'package:ambient_app/domain/mixer_state.dart';
import 'package:ambient_app/domain/preset.dart';
import 'package:ambient_app/state/mixer_controller.dart';
import 'package:ambient_app/state/preset_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeAudioEngine implements AudioEngine {
  int startCalls = 0;
  int pauseCalls = 0;
  int resumeCalls = 0;
  int stopCalls = 0;
  int fadeOutCalls = 0;

  BinauralParams? lastBinaural;
  final Map<String, double> lastAmbientVolumes = {};
  double? lastMasterVolume;
  MediaMetadataInfo? lastMetadata;

  MediaActionCallback? _onPlay;
  MediaActionCallback? _onPause;
  MediaActionCallback? _onStop;

  void simulateHeadphonePause() => _onPause?.call();
  void simulateHeadphonePlay() => _onPlay?.call();
  void simulateHeadphoneStop() => _onStop?.call();

  @override
  Future<void> initialize() async {}

  @override
  void setMediaActionHandlers({
    required MediaActionCallback onPlay,
    required MediaActionCallback onPause,
    required MediaActionCallback onStop,
  }) {
    _onPlay = onPlay;
    _onPause = onPause;
    _onStop = onStop;
  }

  @override
  Future<void> start({
    required BinauralParams binaural,
    required Map<String, double> ambientVolumes,
    required double masterVolume,
    required MediaMetadataInfo mediaMetadata,
  }) async {
    startCalls++;
    lastBinaural = binaural;
    lastAmbientVolumes
      ..clear()
      ..addAll(ambientVolumes);
    lastMasterVolume = masterVolume;
    lastMetadata = mediaMetadata;
  }

  @override
  Future<void> pause({
    Duration fadeOut = const Duration(milliseconds: 200),
  }) async {
    pauseCalls++;
  }

  @override
  Future<void> resume({
    required BinauralParams binaural,
    required Map<String, double> ambientVolumes,
    required double masterVolume,
    required MediaMetadataInfo mediaMetadata,
  }) async {
    resumeCalls++;
    lastBinaural = binaural;
    lastAmbientVolumes
      ..clear()
      ..addAll(ambientVolumes);
    lastMasterVolume = masterVolume;
    lastMetadata = mediaMetadata;
  }

  @override
  Future<void> stop({
    Duration fadeOut = const Duration(milliseconds: 200),
  }) async {
    stopCalls++;
  }

  @override
  void updateBinaural(BinauralParams params) {
    lastBinaural = params;
  }

  @override
  void updateAmbientVolume(String trackId, double volume) {
    lastAmbientVolumes[trackId] = volume;
  }

  @override
  void updateMasterVolume(double volume) {
    lastMasterVolume = volume;
  }

  @override
  void updateMediaMetadata(MediaMetadataInfo metadata) {
    lastMetadata = metadata;
  }

  @override
  Future<void> fadeOutAndStop(Duration duration) async {
    fadeOutCalls++;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'headphone play/pause button pauses and resumes audio cleanly',
    () async {
      final engine = FakeAudioEngine();
      final controller = MixerController(
        engine: engine,
        presetRepository: PresetRepository(),
      );
      await controller.initialize();

      await controller.play();
      expect(controller.state.status, PlaybackStatus.playing);
      expect(controller.state.isMinimalView, isTrue);
      expect(engine.startCalls, 1);

      // Simulate pressing the Pause button on Bluetooth/wired headphones.
      engine.simulateHeadphonePause();
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.status, PlaybackStatus.paused);
      expect(engine.pauseCalls, 1);

      // Simulate pressing the Play button on headphones to resume.
      engine.simulateHeadphonePlay();
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.status, PlaybackStatus.playing);
      expect(engine.resumeCalls, 1);

      controller.dispose();
    },
  );

  test(
    'applying preset and mixing colored noise updates live engine',
    () async {
      final engine = FakeAudioEngine();
      final controller = MixerController(
        engine: engine,
        presetRepository: PresetRepository(),
      );
      await controller.initialize();
      await controller.play();

      final rainyMood = kBuiltInPresets.firstWhere((p) => p.id == 'rainy_mood');
      controller.applyPreset(rainyMood);

      expect(controller.state.binaural.enabled, isFalse);
      expect(engine.lastBinaural?.enabled, isFalse);
      expect(engine.lastAmbientVolumes[AmbientTrackIds.steadyRain], 0.70);
      expect(engine.lastMetadata?.title, 'Rainy Mood');

      controller.setAmbientVolume(AmbientTrackIds.whiteNoise, 0.30);
      expect(controller.state.volumeForTrack(AmbientTrackIds.whiteNoise), 0.30);
      expect(engine.lastAmbientVolumes[AmbientTrackIds.whiteNoise], 0.30);
      expect(controller.state.activePresetName, 'Custom Mix');

      controller.dispose();
    },
  );

  test('saves and deletes custom presets in local storage', () async {
    final engine = FakeAudioEngine();
    final repo = PresetRepository();
    final controller = MixerController(engine: engine, presetRepository: repo);
    await controller.initialize();

    controller.setBeatHz(6.5);
    controller.setAmbientVolume(AmbientTrackIds.pinkNoise, 0.40);

    final saved = await controller.saveCurrentAsPreset(
      name: 'Evening Focus',
      description: 'Theta + pink noise',
    );
    expect(controller.customPresets, contains(saved));

    // Verify reload from SharedPreferences.
    final reloaded = await repo.loadCustomPresets();
    expect(reloaded, hasLength(1));
    expect(reloaded.first.name, 'Evening Focus');

    await controller.deleteCustomPreset(saved.id);
    expect(controller.customPresets, isEmpty);

    controller.dispose();
  });

  test('automatically switches to focus view after inactivity while playing and resets on interaction', () async {
    final engine = FakeAudioEngine();
    final controller = MixerController(
      engine: engine,
      presetRepository: PresetRepository(),
      autoFocusTimeout: const Duration(milliseconds: 120),
    );
    await controller.initialize();

    // Stopped: should NOT auto-switch to Focus View.
    await Future<void>.delayed(const Duration(milliseconds: 160));
    expect(controller.state.isMinimalView, isFalse);

    // Start playing, then open Configuring view.
    await controller.play();
    controller.setMinimalView(false);
    expect(controller.state.isMinimalView, isFalse);

    // Interaction at 70ms resets the 120ms inactivity timer.
    await Future<void>.delayed(const Duration(milliseconds: 70));
    controller.recordUserInteraction();
    await Future<void>.delayed(const Duration(milliseconds: 70));
    expect(controller.state.isMinimalView, isFalse);

    // Full 120ms without interaction triggers automatic Focus View.
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(controller.state.isMinimalView, isTrue);

    // Pausing in Configuring view must NOT auto-switch to Focus View.
    controller.setMinimalView(false);
    await controller.pause();
    await Future<void>.delayed(const Duration(milliseconds: 160));
    expect(controller.state.isMinimalView, isFalse);

    controller.dispose();
  });
}
