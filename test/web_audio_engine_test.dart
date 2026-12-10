@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:math' as math;

import 'package:ambient_app/audio/audio_engine.dart';
import 'package:ambient_app/audio/noise_generator.dart';
import 'package:ambient_app/audio/web_audio_engine.dart';
import 'package:ambient_app/domain/ambient_track.dart';
import 'package:ambient_app/domain/binaural_params.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:web/web.dart' as web;

void main() {
  test(
    'OfflineAudioContext loops noise continuously past 20 seconds',
    () async {
      const sampleRate = 8000;
      const renderSeconds = 20;
      final offline = web.OfflineAudioContext(
        2.toJS,
        sampleRate * renderSeconds,
        sampleRate,
      );

      final left = NoiseGenerator.generatePinkNoise(
        sampleRate: sampleRate,
        durationSeconds: 4.0,
        seed: 201,
      );
      final right = NoiseGenerator.generatePinkNoise(
        sampleRate: sampleRate,
        durationSeconds: 4.0,
        seed: 202,
      );
      final buf = offline.createBuffer(2, left.length, sampleRate);
      buf.copyToChannel(left.toJS, 0);
      buf.copyToChannel(right.toJS, 1);

      final src = offline.createBufferSource()
        ..buffer = buf
        ..loop = true
        ..loopStart = 0
        ..loopEnd = buf.duration;
      src.connect(offline.destination);
      src.start();

      final rendered = await offline.startRendering().toDart;
      final ch0 = rendered.getChannelData(0).toDart;

      double rmsAt(int sec) {
        final start = sec * sampleRate;
        final end = math.min(start + sampleRate, ch0.length);
        var sum = 0.0;
        for (var i = start; i < end; i++) {
          sum += ch0[i] * ch0[i];
        }
        return math.sqrt(sum / (end - start));
      }

      // Verify continuous audio energy well past the ~3.6s loop boundary.
      expect(rmsAt(1), greaterThan(0.01));
      expect(rmsAt(6), greaterThan(0.01));
      expect(rmsAt(12), greaterThan(0.01));
      expect(rmsAt(18), greaterThan(0.01));
    },
  );

  test('WebAudioEngine starts all ambient layers immediately on start() and resume()', () async {
    final engine = WebAudioEngine();
    await engine.initialize();

    const metadata = MediaMetadataInfo(
      title: 'Rainy Mood',
      subtitle: 'Steady Rain + Distant Thunder',
    );
    const volumes = {
      AmbientTrackIds.steadyRain: 0.70,
      AmbientTrackIds.distantThunder: 0.35,
      AmbientTrackIds.oceanWaves: 0.40,
      AmbientTrackIds.pinkNoise: 0.25,
    };

    await engine.start(
      binaural: const BinauralParams(enabled: true, volume: 0.35),
      ambientVolumes: volumes,
      masterVolume: 0.75,
      mediaMetadata: metadata,
    );

    expect(engine.isRunning, isTrue);
    expect(
      engine.activeLayerIds,
      containsAll([
        AmbientTrackIds.steadyRain,
        AmbientTrackIds.distantThunder,
        AmbientTrackIds.oceanWaves,
        AmbientTrackIds.pinkNoise,
      ]),
    );

    // Pause and resume must cleanly restart every ambient layer.
    await engine.pause(fadeOut: const Duration(milliseconds: 30));
    expect(engine.isRunning, isFalse);
    expect(engine.activeLayerIds, isEmpty);

    await engine.resume(
      binaural: const BinauralParams(enabled: true, volume: 0.35),
      ambientVolumes: volumes,
      masterVolume: 0.75,
      mediaMetadata: metadata,
    );

    expect(engine.isRunning, isTrue);
    expect(
      engine.activeLayerIds,
      containsAll([
        AmbientTrackIds.steadyRain,
        AmbientTrackIds.distantThunder,
        AmbientTrackIds.oceanWaves,
        AmbientTrackIds.pinkNoise,
      ]),
    );

    // Rapid pause -> immediate resume must not lose ambient layers to stale teardown.
    final pendingPause = engine.pause(
      fadeOut: const Duration(milliseconds: 120),
    );
    await engine.resume(
      binaural: const BinauralParams(enabled: true, volume: 0.35),
      ambientVolumes: volumes,
      masterVolume: 0.75,
      mediaMetadata: metadata,
    );
    await pendingPause;

    expect(engine.isRunning, isTrue);
    expect(engine.activeLayerIds, contains(AmbientTrackIds.steadyRain));

    await engine.dispose();
  });
}
