import 'package:ambient_app/audio/noise_generator.dart';
import 'package:ambient_app/domain/ambient_track.dart';
import 'package:ambient_app/domain/binaural_params.dart';
import 'package:ambient_app/domain/preset.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BinauralParams', () {
    test('splits left and right frequencies symmetrically around carrier', () {
      const params = BinauralParams(carrierHz: 200.0, beatHz: 10.0);
      expect(params.leftHz, closeTo(195.0, 1e-6));
      expect(params.rightHz, closeTo(205.0, 1e-6));
      expect(params.rightHz - params.leftHz, closeTo(10.0, 1e-6));
    });

    test('classifies all five brainwave bands accurately', () {
      expect(BrainwaveBand.fromBeatFrequency(2.5), BrainwaveBand.delta);
      expect(BrainwaveBand.fromBeatFrequency(4.0), BrainwaveBand.theta);
      expect(BrainwaveBand.fromBeatFrequency(7.5), BrainwaveBand.theta);
      expect(BrainwaveBand.fromBeatFrequency(8.0), BrainwaveBand.alpha);
      expect(BrainwaveBand.fromBeatFrequency(10.0), BrainwaveBand.alpha);
      expect(BrainwaveBand.fromBeatFrequency(16.0), BrainwaveBand.beta);
      expect(BrainwaveBand.fromBeatFrequency(40.0), BrainwaveBand.gamma);
    });

    test('clamps out-of-range values on copyWith and fromJson', () {
      final clamped = const BinauralParams().copyWith(
        carrierHz: 999.0,
        beatHz: -5.0,
        volume: 2.5,
      );
      expect(clamped.carrierHz, BinauralParams.maxCarrierHz);
      expect(clamped.beatHz, BinauralParams.minBeatHz);
      expect(clamped.volume, 1.0);

      final roundTrip = BinauralParams.fromJson(clamped.toJson());
      expect(roundTrip, clamped);
    });
  });

  group('AppPreset & AmbientTrack catalog', () {
    test(
      'all built-in presets have unique IDs and valid ambient track IDs',
      () {
        final ids = <String>{};
        final validTrackIds = kAmbientTracks.map((t) => t.id).toSet();

        expect(kBuiltInPresets.length, 10);
        expect(
          validTrackIds,
          containsAll([
            AmbientTrackIds.steadyRain,
            AmbientTrackIds.distantThunder,
            AmbientTrackIds.oceanWaves,
            AmbientTrackIds.forestWind,
            AmbientTrackIds.cracklingFireplace,
            AmbientTrackIds.whiteNoise,
            AmbientTrackIds.pinkNoise,
            AmbientTrackIds.brownNoise,
          ]),
        );

        for (final preset in kBuiltInPresets) {
          expect(
            ids.add(preset.id),
            isTrue,
            reason: 'Duplicate ID ${preset.id}',
          );
          for (final trackId in preset.ambientVolumes.keys) {
            expect(validTrackIds, contains(trackId));
          }
        }
      },
    );

    test('AppPreset serializes and deserializes losslessly', () {
      final preset = kBuiltInPresets.first;
      final restored = AppPreset.fromJson(preset.toJson());
      expect(restored, preset);
    });
  });

  group('NoiseGenerator & SilentWavBuilder', () {
    test(
      'generates bounded non-zero PCM buffers for white, pink, and brown',
      () {
        for (final buffer in [
          NoiseGenerator.generateWhiteNoise(
            sampleRate: 8000,
            durationSeconds: 2,
          ),
          NoiseGenerator.generatePinkNoise(
            sampleRate: 8000,
            durationSeconds: 2,
          ),
          NoiseGenerator.generateBrownNoise(
            sampleRate: 8000,
            durationSeconds: 2,
          ),
        ]) {
          expect(buffer.length, greaterThan(8000));
          var maxAbs = 0.0;
          for (final sample in buffer) {
            expect(sample.isFinite, isTrue);
            final abs = sample.abs();
            if (abs > maxAbs) maxAbs = abs;
          }
          expect(maxAbs, greaterThan(0.05));
          expect(maxAbs, lessThanOrEqualTo(1.0));
        }
      },
    );

    test(
      'builds valid 6-second silent WAV header for Media Session anchor',
      () {
        final wav = SilentWavBuilder.buildSilentWav(
          durationSeconds: 6,
          sampleRate: 8000,
        );
        expect(wav.length, 44 + 6 * 8000);
        // RIFF....WAVE
        expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
        expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
        expect(String.fromCharCodes(wav.sublist(12, 16)), 'fmt ');
        expect(String.fromCharCodes(wav.sublist(36, 40)), 'data');
        // PCM payload filled with 8-bit silence (0x80)
        expect(wav[44], 0x80);
        expect(wav.last, 0x80);
      },
    );
  });
}
