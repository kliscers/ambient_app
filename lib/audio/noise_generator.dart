/// Pure Dart DSP utilities for seamless colored noise and silent WAV anchor generation.
///
/// Shared across Web and future native Android implementations with zero
/// platform-specific dependencies.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// Synthesizes seamless looping stereo PCM buffers for colored noise layers.
abstract final class NoiseGenerator {
  /// Generates a seamlessly looping white noise buffer with subtle high-end softening.
  static Float32List generateWhiteNoise({
    required int sampleRate,
    double durationSeconds = 8.0,
    int seed = 101,
  }) {
    final length = (sampleRate * durationSeconds).round();
    final rng = math.Random(seed);
    final raw = Float32List(length);

    // Gentle 1-pole low-pass to prevent harsh aliasing sheen while preserving crispness.
    var prev = 0.0;
    const alpha = 0.72;
    for (var i = 0; i < length; i++) {
      final white = rng.nextDouble() * 2.0 - 1.0;
      prev = prev + alpha * (white - prev);
      raw[i] = prev * 0.28;
    }

    return _applyLoopCrossfade(raw, sampleRate: sampleRate);
  }

  /// Generates a seamlessly looping pink (1/f) noise buffer using Paul Kellet's filter.
  static Float32List generatePinkNoise({
    required int sampleRate,
    double durationSeconds = 8.0,
    int seed = 202,
  }) {
    final length = (sampleRate * durationSeconds).round();
    final rng = math.Random(seed);
    final raw = Float32List(length);

    var b0 = 0.0;
    var b1 = 0.0;
    var b2 = 0.0;
    var b3 = 0.0;
    var b4 = 0.0;
    var b5 = 0.0;
    var b6 = 0.0;

    for (var i = 0; i < length; i++) {
      final white = rng.nextDouble() * 2.0 - 1.0;
      b0 = 0.99886 * b0 + white * 0.0555179;
      b1 = 0.99332 * b1 + white * 0.0750759;
      b2 = 0.96900 * b2 + white * 0.1538520;
      b3 = 0.86650 * b3 + white * 0.3104856;
      b4 = 0.55000 * b4 + white * 0.5329522;
      b5 = -0.7616 * b5 - white * 0.0168980;
      final pink = b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362;
      b6 = white * 0.115926;
      raw[i] = (pink * 0.065).clamp(-0.95, 0.95);
    }

    return _applyLoopCrossfade(raw, sampleRate: sampleRate);
  }

  /// Generates a seamlessly looping brown/red (1/f^2) noise buffer via leaky integration.
  static Float32List generateBrownNoise({
    required int sampleRate,
    double durationSeconds = 8.0,
    int seed = 303,
  }) {
    final length = (sampleRate * durationSeconds).round();
    final rng = math.Random(seed);
    final raw = Float32List(length);

    var lastOut = 0.0;
    var peak = 0.001;
    for (var i = 0; i < length; i++) {
      final white = rng.nextDouble() * 2.0 - 1.0;
      lastOut = (lastOut + 0.02 * white) / 1.02;
      raw[i] = lastOut;
      final absVal = lastOut.abs();
      if (absVal > peak) peak = absVal;
    }

    // Normalize gently to consistent listening loudness.
    final scale = 0.42 / peak;
    for (var i = 0; i < length; i++) {
      raw[i] *= scale;
    }

    return _applyLoopCrossfade(raw, sampleRate: sampleRate);
  }

  /// Applies an equal-power loop crossfade so sample N-1 wraps cleanly into sample 0.
  static Float32List _applyLoopCrossfade(
    Float32List samples, {
    required int sampleRate,
    double crossfadeSeconds = 0.4,
  }) {
    final fadeSamples = math.min(
      (sampleRate * crossfadeSeconds).round(),
      samples.length ~/ 4,
    );
    if (fadeSamples <= 1) return samples;

    final outLength = samples.length - fadeSamples;
    final out = Float32List(outLength);

    // Copy middle body untouched.
    for (var i = fadeSamples; i < outLength; i++) {
      out[i] = samples[i];
    }

    // Blend the tail into the head with an equal-power cosine/sine curve.
    for (var i = 0; i < fadeSamples; i++) {
      final t = i / fadeSamples;
      final fadeIn = math.sin(t * math.pi * 0.5);
      final fadeOut = math.cos(t * math.pi * 0.5);
      out[i] = samples[i] * fadeIn + samples[outLength + i] * fadeOut;
    }

    return out;
  }
}

/// Builds a compact valid silent PCM WAV file in memory.
///
/// Used as a >= 5 second looping `<audio>` anchor on Web so mobile and desktop
/// browsers claim full OS audio focus and forward Bluetooth/wired headphone
/// play/pause button presses to the Web Media Session API.
abstract final class SilentWavBuilder {
  static Uint8List buildSilentWav({
    int durationSeconds = 6,
    int sampleRate = 8000,
  }) {
    const numChannels = 1;
    const bitsPerSample = 8; // Unsigned 8-bit PCM where 0x80 = exact silence.
    final dataSize = durationSeconds * sampleRate * numChannels;
    final fileSize = 44 + dataSize;
    final bytes = Uint8List(fileSize);
    final header = ByteData.sublistView(bytes);

    // "RIFF"
    bytes.setRange(0, 4, [0x52, 0x49, 0x46, 0x46]);
    header.setUint32(4, fileSize - 8, Endian.little);
    // "WAVE"
    bytes.setRange(8, 12, [0x57, 0x41, 0x56, 0x45]);
    // "fmt "
    bytes.setRange(12, 16, [0x66, 0x6D, 0x74, 0x20]);
    header.setUint32(16, 16, Endian.little); // PCM subchunk size
    header.setUint16(20, 1, Endian.little); // AudioFormat = 1 (PCM)
    header.setUint16(22, numChannels, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(
      28,
      sampleRate * numChannels * (bitsPerSample ~/ 8),
      Endian.little,
    );
    header.setUint16(32, numChannels * (bitsPerSample ~/ 8), Endian.little);
    header.setUint16(34, bitsPerSample, Endian.little);
    // "data"
    bytes.setRange(36, 40, [0x64, 0x61, 0x74, 0x61]);
    header.setUint32(40, dataSize, Endian.little);

    // Fill 8-bit PCM midpoint (128 = digital silence).
    bytes.fillRange(44, fileSize, 0x80);
    return bytes;
  }
}
