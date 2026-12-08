/// Web Audio API implementation of [AudioEngine] using `package:web`.
///
/// Features:
/// - Strict stereo channel isolation for binaural beats via `ChannelMergerNode(2)`
/// - Click-free exponential/target ramps on all frequency and volume changes
/// - Multi-layer ambient engine supporting drop-in recorded loops (`assets/audio/*.m4a`)
///   with built-in organic procedural soundscapes for all 8 starter layers
/// - Reliable headphone Play/Pause button & OS media control support via the
///   Web Media Session API paired with a looping 6-second silent `<audio>` anchor
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../domain/ambient_track.dart';
import '../domain/binaural_params.dart';
import 'audio_engine.dart';
import 'noise_generator.dart';

/// Factory resolved via conditional imports in `audio_engine_factory.dart`.
AudioEngine createPlatformAudioEngine() => WebAudioEngine();

/// Web Audio API + Media Session implementation of [AudioEngine].
class WebAudioEngine implements AudioEngine {
  static const double _paramTimeConstant = 0.018;
  static const double _minGain = 0.0001;

  web.AudioContext? _ctx;
  web.GainNode? _masterGain;
  web.GainNode? _binauralGain;
  web.GainNode? _ambientBusGain;
  web.ChannelMergerNode? _binauralMerger;

  web.OscillatorNode? _leftOsc;
  web.OscillatorNode? _rightOsc;

  final Map<String, _AmbientLayerHandle> _activeLayers = {};
  final Map<String, web.AudioBuffer> _noiseBuffers = {};
  final Map<String, web.AudioBuffer?> _decodedAssetCache = {};

  Map<String, double> _lastAmbientVolumes = const {};
  double _lastMasterVolume = 0.75;
  bool _isRunning = false;

  // Headphone Play/Pause & OS Media Session bridge.
  web.HTMLAudioElement? _mediaAnchor;
  String? _anchorBlobUrl;
  bool _isSyncingAnchor = false;
  MediaActionCallback? _onPlayHandler;
  MediaActionCallback? _onPauseHandler;
  MediaActionCallback? _onStopHandler;
  JSFunction? _jsPlayHandler;
  JSFunction? _jsPauseHandler;
  JSFunction? _jsStopHandler;
  JSFunction? _anchorPlayListener;
  JSFunction? _anchorPauseListener;

  @override
  Future<void> initialize() async {
    _ensureMediaAnchor();
    _bindMediaSessionHandlers();
  }

  @override
  void setMediaActionHandlers({
    required MediaActionCallback onPlay,
    required MediaActionCallback onPause,
    required MediaActionCallback onStop,
  }) {
    _onPlayHandler = onPlay;
    _onPauseHandler = onPause;
    _onStopHandler = onStop;
    _bindMediaSessionHandlers();
  }

  @override
  Future<void> start({
    required BinauralParams binaural,
    required Map<String, double> ambientVolumes,
    required double masterVolume,
    required MediaMetadataInfo mediaMetadata,
  }) async {
    _lastAmbientVolumes = Map<String, double>.from(ambientVolumes);
    _lastMasterVolume = masterVolume.clamp(0.0, 1.0);

    final ctx = _ensureAudioContext();
    await _resumeContext(ctx);
    await _startMediaAnchor(mediaMetadata);

    if (_isRunning) {
      updateBinaural(binaural);
      for (final track in kAmbientTracks) {
        updateAmbientVolume(track.id, _lastAmbientVolumes[track.id] ?? 0.0);
      }
      updateMasterVolume(_lastMasterVolume);
      return;
    }

    final now = ctx.currentTime;
    final master = _masterGain!;
    master.gain.cancelScheduledValues(now);
    master.gain.setValueAtTime(_minGain, now);
    master.gain.linearRampToValueAtTime(
      math.max(_lastMasterVolume, _minGain),
      now + 0.22,
    );

    _startBinauralNodes(ctx, binaural);
    await _syncAmbientLayers(ctx, _lastAmbientVolumes);
    _isRunning = true;
    _setMediaPlaybackState('playing');
  }

  @override
  Future<void> pause({
    Duration fadeOut = const Duration(milliseconds: 200),
  }) async {
    if (!_isRunning) {
      _pauseMediaAnchor();
      _setMediaPlaybackState('paused');
      return;
    }

    final ctx = _ctx;
    final master = _masterGain;
    if (ctx != null && master != null) {
      final seconds = math.max(fadeOut.inMilliseconds / 1000.0, 0.03);
      final now = ctx.currentTime;
      master.gain.cancelScheduledValues(now);
      master.gain.setValueAtTime(math.max(master.gain.value, _minGain), now);
      master.gain.linearRampToValueAtTime(_minGain, now + seconds);
      await Future<void>.delayed(fadeOut + const Duration(milliseconds: 25));
      _teardownRunningNodes();
      try {
        await ctx.suspend().toDart;
      } catch (_) {}
    } else {
      _teardownRunningNodes();
    }

    _isRunning = false;
    _pauseMediaAnchor();
    _setMediaPlaybackState('paused');
  }

  @override
  Future<void> resume({
    required BinauralParams binaural,
    required Map<String, double> ambientVolumes,
    required double masterVolume,
    required MediaMetadataInfo mediaMetadata,
  }) async {
    await start(
      binaural: binaural,
      ambientVolumes: ambientVolumes,
      masterVolume: masterVolume,
      mediaMetadata: mediaMetadata,
    );
  }

  @override
  Future<void> stop({
    Duration fadeOut = const Duration(milliseconds: 200),
  }) async {
    await pause(fadeOut: fadeOut);
    _setMediaPlaybackState('none');
  }

  @override
  void updateBinaural(BinauralParams params) {
    final ctx = _ctx;
    if (!_isRunning || ctx == null) return;

    final now = ctx.currentTime;
    final left = _leftOsc;
    final right = _rightOsc;
    final gainNode = _binauralGain;
    if (left != null && right != null && gainNode != null) {
      left.frequency.setTargetAtTime(params.leftHz, now, _paramTimeConstant);
      right.frequency.setTargetAtTime(params.rightHz, now, _paramTimeConstant);
      final targetGain = params.enabled
          ? _binauralTargetGain(params.volume)
          : 0.0;
      gainNode.gain.setTargetAtTime(targetGain, now, _paramTimeConstant);
    }
  }

  @override
  void updateAmbientVolume(String trackId, double volume) {
    final clamped = volume.clamp(0.0, 1.0);
    _lastAmbientVolumes[trackId] = clamped;
    final ctx = _ctx;
    if (!_isRunning || ctx == null) return;

    final existing = _activeLayers[trackId];
    if (clamped <= 0.001) {
      if (existing != null) {
        final now = ctx.currentTime;
        existing.gain.gain.setTargetAtTime(0.0, now, _paramTimeConstant);
        unawaited(_stopLayerAfterDelay(trackId, existing));
      }
      return;
    }

    if (existing != null) {
      existing.gain.gain.setTargetAtTime(
        _ambientTargetGain(clamped),
        ctx.currentTime,
        _paramTimeConstant,
      );
    } else {
      unawaited(_startAmbientLayer(ctx, trackId, clamped));
    }
  }

  @override
  void updateMasterVolume(double volume) {
    _lastMasterVolume = volume.clamp(0.0, 1.0);
    final ctx = _ctx;
    final master = _masterGain;
    if (!_isRunning || ctx == null || master == null) return;
    master.gain.setTargetAtTime(
      math.max(_lastMasterVolume, _minGain),
      ctx.currentTime,
      _paramTimeConstant,
    );
  }

  @override
  void updateMediaMetadata(MediaMetadataInfo metadata) {
    _setMediaMetadata(metadata);
  }

  @override
  Future<void> fadeOutAndStop(Duration duration) async {
    await stop(fadeOut: duration);
  }

  @override
  Future<void> dispose() async {
    _teardownRunningNodes();
    _isRunning = false;
    _disposeMediaAnchor();
    _unbindMediaSessionHandlers();
    final ctx = _ctx;
    _ctx = null;
    if (ctx != null) {
      try {
        await ctx.close().toDart;
      } catch (_) {}
    }
  }

  // ---------------------------------------------------------------------------
  // Core Web Audio Graph Setup
  // ---------------------------------------------------------------------------

  web.AudioContext _ensureAudioContext() {
    final existing = _ctx;
    if (existing != null) return existing;

    final ctx = web.AudioContext();
    final master = ctx.createGain();
    master.gain.value = _lastMasterVolume;
    master.connect(ctx.destination);

    final binauralGain = ctx.createGain();
    binauralGain.gain.value = 0.0;
    binauralGain.connect(master);

    final merger = ctx.createChannelMerger(2);
    merger.connect(binauralGain);

    final ambientBus = ctx.createGain();
    ambientBus.gain.value = 1.0;
    ambientBus.connect(master);

    _ctx = ctx;
    _masterGain = master;
    _binauralGain = binauralGain;
    _binauralMerger = merger;
    _ambientBusGain = ambientBus;
    return ctx;
  }

  Future<void> _resumeContext(web.AudioContext ctx) async {
    if (ctx.state == 'suspended') {
      try {
        await ctx.resume().toDart;
      } catch (_) {}
    }
  }

  void _startBinauralNodes(web.AudioContext ctx, BinauralParams params) {
    _stopBinauralNodes();

    final leftOsc = ctx.createOscillator();
    leftOsc.type = 'sine';
    leftOsc.frequency.setValueAtTime(params.leftHz, ctx.currentTime);

    final rightOsc = ctx.createOscillator();
    rightOsc.type = 'sine';
    rightOsc.frequency.setValueAtTime(params.rightHz, ctx.currentTime);

    final merger = _binauralMerger!;
    // Strict channel isolation: input 0 = Left ear only, input 1 = Right ear only.
    leftOsc.connect(merger, 0, 0);
    rightOsc.connect(merger, 0, 1);

    final targetGain = params.enabled
        ? _binauralTargetGain(params.volume)
        : 0.0;
    final gain = _binauralGain!;
    gain.gain.cancelScheduledValues(ctx.currentTime);
    gain.gain.setValueAtTime(targetGain, ctx.currentTime);

    leftOsc.start();
    rightOsc.start();

    _leftOsc = leftOsc;
    _rightOsc = rightOsc;
  }

  void _stopBinauralNodes() {
    for (final osc in [_leftOsc, _rightOsc]) {
      if (osc != null) {
        try {
          osc.stop();
          osc.disconnect();
        } catch (_) {}
      }
    }
    _leftOsc = null;
    _rightOsc = null;
  }

  void _teardownRunningNodes() {
    _stopBinauralNodes();
    for (final handle in _activeLayers.values) {
      handle.dispose();
    }
    _activeLayers.clear();
  }

  /// Keeps pure sine tones gentle and comfortable even at high slider values.
  double _binauralTargetGain(double volume) => volume.clamp(0.0, 1.0) * 0.28;

  /// Perceptual volume curve for ambient layers.
  double _ambientTargetGain(double volume) {
    final v = volume.clamp(0.0, 1.0);
    return v * v * 0.85;
  }

  // ---------------------------------------------------------------------------
  // Hybrid Ambient Soundscape Layers (Recorded Loop + Organic Procedural Synth)
  // ---------------------------------------------------------------------------

  Future<void> _syncAmbientLayers(
    web.AudioContext ctx,
    Map<String, double> volumes,
  ) async {
    for (final entry in volumes.entries) {
      if (entry.value > 0.001) {
        await _startAmbientLayer(ctx, entry.key, entry.value);
      }
    }
  }

  Future<void> _stopLayerAfterDelay(
    String trackId,
    _AmbientLayerHandle handle,
  ) async {
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if ((_lastAmbientVolumes[trackId] ?? 0.0) <= 0.001 &&
        identical(_activeLayers[trackId], handle)) {
      _activeLayers.remove(trackId);
      handle.dispose();
    }
  }

  Future<void> _startAmbientLayer(
    web.AudioContext ctx,
    String trackId,
    double volume,
  ) async {
    if (_activeLayers.containsKey(trackId)) {
      _activeLayers[trackId]!.gain.gain.setTargetAtTime(
        _ambientTargetGain(volume),
        ctx.currentTime,
        _paramTimeConstant,
      );
      return;
    }

    final layerGain = ctx.createGain();
    layerGain.gain.setValueAtTime(_minGain, ctx.currentTime);
    layerGain.gain.setTargetAtTime(
      _ambientTargetGain(volume),
      ctx.currentTime,
      0.06,
    );
    layerGain.connect(_ambientBusGain!);

    final track = findAmbientTrack(trackId);
    web.AudioBuffer? recordedBuffer;
    if (track?.optionalAssetPath != null) {
      recordedBuffer = await _tryLoadOptionalAsset(
        ctx,
        track!.optionalAssetPath!,
      );
    }

    // Re-check in case playback stopped or muted while awaiting asset probe.
    if (!_isRunning || (_lastAmbientVolumes[trackId] ?? 0.0) <= 0.001) {
      try {
        layerGain.disconnect();
      } catch (_) {}
      return;
    }

    final _AmbientLayerHandle handle;
    if (recordedBuffer != null) {
      handle = _buildLoopingBufferLayer(ctx, recordedBuffer, layerGain);
    } else {
      handle = _buildProceduralLayer(ctx, trackId, layerGain);
    }
    _activeLayers[trackId] = handle;
  }

  Future<web.AudioBuffer?> _tryLoadOptionalAsset(
    web.AudioContext ctx,
    String assetPath,
  ) async {
    if (_decodedAssetCache.containsKey(assetPath)) {
      return _decodedAssetCache[assetPath];
    }
    try {
      // Flutter web bundles declared assets under `assets/<assetPath>`.
      final response = await web.window.fetch('assets/$assetPath'.toJS).toDart;
      if (!response.ok) {
        _decodedAssetCache[assetPath] = null;
        return null;
      }
      final arrayBuffer = await response.arrayBuffer().toDart;
      final decoded = await ctx.decodeAudioData(arrayBuffer).toDart;
      _decodedAssetCache[assetPath] = decoded;
      return decoded;
    } catch (_) {
      _decodedAssetCache[assetPath] = null;
      return null;
    }
  }

  _AmbientLayerHandle _buildLoopingBufferLayer(
    web.AudioContext ctx,
    web.AudioBuffer buffer,
    web.GainNode outputGain,
  ) {
    final source = ctx.createBufferSource();
    source.buffer = buffer;
    source.loop = true;
    source.connect(outputGain);
    source.start();
    return _AmbientLayerHandle(gain: outputGain, stoppables: [source]);
  }

  web.AudioBuffer _getOrCreateNoiseBuffer(web.AudioContext ctx, String kind) {
    final cached = _noiseBuffers[kind];
    if (cached != null) return cached;

    final sr = ctx.sampleRate.round();
    final Float32List left;
    final Float32List right;
    switch (kind) {
      case AmbientTrackIds.whiteNoise:
        left = NoiseGenerator.generateWhiteNoise(sampleRate: sr, seed: 101);
        right = NoiseGenerator.generateWhiteNoise(sampleRate: sr, seed: 102);
      case AmbientTrackIds.brownNoise:
        left = NoiseGenerator.generateBrownNoise(sampleRate: sr, seed: 301);
        right = NoiseGenerator.generateBrownNoise(sampleRate: sr, seed: 302);
      case AmbientTrackIds.pinkNoise:
      default:
        left = NoiseGenerator.generatePinkNoise(sampleRate: sr, seed: 201);
        right = NoiseGenerator.generatePinkNoise(sampleRate: sr, seed: 202);
    }

    final buffer = ctx.createBuffer(2, left.length, sr);
    buffer.copyToChannel(left.toJS, 0);
    buffer.copyToChannel(right.toJS, 1);
    _noiseBuffers[kind] = buffer;
    return buffer;
  }

  _AmbientLayerHandle _buildProceduralLayer(
    web.AudioContext ctx,
    String trackId,
    web.GainNode outputGain,
  ) {
    switch (trackId) {
      case AmbientTrackIds.whiteNoise:
      case AmbientTrackIds.pinkNoise:
      case AmbientTrackIds.brownNoise:
        final buf = _getOrCreateNoiseBuffer(ctx, trackId);
        return _buildLoopingBufferLayer(ctx, buf, outputGain);

      case AmbientTrackIds.steadyRain:
        return _buildSteadyRain(ctx, outputGain);

      case AmbientTrackIds.distantThunder:
        return _buildDistantThunder(ctx, outputGain);

      case AmbientTrackIds.oceanWaves:
        return _buildOceanWaves(ctx, outputGain);

      case AmbientTrackIds.forestWind:
        return _buildForestWind(ctx, outputGain);

      case AmbientTrackIds.cracklingFireplace:
        return _buildFireplace(ctx, outputGain);

      default:
        final buf = _getOrCreateNoiseBuffer(ctx, AmbientTrackIds.pinkNoise);
        return _buildLoopingBufferLayer(ctx, buf, outputGain);
    }
  }

  /// Steady Rain: warm rainfall bed + crisp surface patter + subtle stochastic droplets.
  _AmbientLayerHandle _buildSteadyRain(
    web.AudioContext ctx,
    web.GainNode outputGain,
  ) {
    final pinkBuf = _getOrCreateNoiseBuffer(ctx, AmbientTrackIds.pinkNoise);
    final whiteBuf = _getOrCreateNoiseBuffer(ctx, AmbientTrackIds.whiteNoise);

    // Bed 1: Warm mid-low rainfall body.
    final bedSrc = ctx.createBufferSource()
      ..buffer = pinkBuf
      ..loop = true;
    final bedFilter = ctx.createBiquadFilter()
      ..type = 'bandpass'
      ..frequency.value = 780
      ..Q.value = 0.55;
    final bedGain = ctx.createGain()..gain.value = 0.95;
    bedSrc.connect(bedFilter);
    bedFilter.connect(bedGain);
    bedGain.connect(outputGain);

    // Bed 2: Soft high-frequency raindrop mist.
    final mistSrc = ctx.createBufferSource()
      ..buffer = whiteBuf
      ..loop = true;
    final mistFilter = ctx.createBiquadFilter()
      ..type = 'bandpass'
      ..frequency.value = 3200
      ..Q.value = 0.85;
    final mistGain = ctx.createGain()..gain.value = 0.28;
    mistSrc.connect(mistFilter);
    mistFilter.connect(mistGain);
    mistGain.connect(outputGain);

    // Gentle modulation so rainfall breathes subtly rather than sounding static.
    final lfo = ctx.createOscillator()
      ..type = 'sine'
      ..frequency.value = 0.09;
    final lfoDepth = ctx.createGain()..gain.value = 0.08;
    lfo.connect(lfoDepth);
    lfoDepth.connect(bedGain.gain);

    bedSrc.start();
    mistSrc.start();
    lfo.start();

    return _AmbientLayerHandle(
      gain: outputGain,
      stoppables: [bedSrc, mistSrc, lfo],
      extraNodes: [bedFilter, bedGain, mistFilter, mistGain, lfoDepth],
    );
  }

  /// Distant Thunder: low ambient storm rumble + organic randomized distant rolls.
  _AmbientLayerHandle _buildDistantThunder(
    web.AudioContext ctx,
    web.GainNode outputGain,
  ) {
    final brownBuf = _getOrCreateNoiseBuffer(ctx, AmbientTrackIds.brownNoise);

    // Subtle constant distant storm floor.
    final floorSrc = ctx.createBufferSource()
      ..buffer = brownBuf
      ..loop = true;
    final floorFilter = ctx.createBiquadFilter()
      ..type = 'lowpass'
      ..frequency.value = 110;
    final floorGain = ctx.createGain()..gain.value = 0.14;
    floorSrc.connect(floorFilter);
    floorFilter.connect(floorGain);
    floorGain.connect(outputGain);
    floorSrc.start();

    // Rolling thunder envelope generator.
    final rumbleSrc = ctx.createBufferSource()
      ..buffer = brownBuf
      ..loop = true;
    final rumbleFilter = ctx.createBiquadFilter()
      ..type = 'lowpass'
      ..frequency.value = 145
      ..Q.value = 0.9;
    final rumbleEnv = ctx.createGain()..gain.value = 0.0001;
    final panner = ctx.createStereoPanner()..pan.value = 0.0;
    rumbleSrc.connect(rumbleFilter);
    rumbleFilter.connect(rumbleEnv);
    rumbleEnv.connect(panner);
    panner.connect(outputGain);
    rumbleSrc.start();

    final rng = math.Random();
    void scheduleRoll() {
      if (!_isRunning) return;
      final now = ctx.currentTime;
      final peak = 0.55 + rng.nextDouble() * 0.45;
      final attack = 0.4 + rng.nextDouble() * 0.8;
      final tail = 3.0 + rng.nextDouble() * 3.5;
      panner.pan.setValueAtTime((rng.nextDouble() * 1.2) - 0.6, now);

      rumbleEnv.gain.cancelScheduledValues(now);
      rumbleEnv.gain.setValueAtTime(0.0001, now);
      rumbleEnv.gain.linearRampToValueAtTime(peak, now + attack);
      // Secondary distant echo swell.
      rumbleEnv.gain.linearRampToValueAtTime(peak * 0.45, now + attack + 0.9);
      rumbleEnv.gain.linearRampToValueAtTime(peak * 0.65, now + attack + 1.6);
      rumbleEnv.gain.exponentialRampToValueAtTime(0.0001, now + attack + tail);
    }

    // Trigger an initial gentle roll shortly after enabling, then every 12–20 s.
    final initialTimer = Timer(const Duration(seconds: 2), scheduleRoll);
    final periodicTimer = Timer.periodic(
      const Duration(seconds: 14),
      (_) => scheduleRoll(),
    );

    return _AmbientLayerHandle(
      gain: outputGain,
      stoppables: [floorSrc, rumbleSrc],
      extraNodes: [floorFilter, floorGain, rumbleFilter, rumbleEnv, panner],
      timers: [initialTimer, periodicTimer],
    );
  }

  /// Ocean Waves: slow dual-phase surf swells with rhythmic shore foam wash.
  _AmbientLayerHandle _buildOceanWaves(
    web.AudioContext ctx,
    web.GainNode outputGain,
  ) {
    final pinkBuf = _getOrCreateNoiseBuffer(ctx, AmbientTrackIds.pinkNoise);
    final brownBuf = _getOrCreateNoiseBuffer(ctx, AmbientTrackIds.brownNoise);

    // Deep surf swell.
    final swellSrc = ctx.createBufferSource()
      ..buffer = brownBuf
      ..loop = true;
    final swellFilter = ctx.createBiquadFilter()
      ..type = 'lowpass'
      ..frequency.value = 320;
    final swellGain = ctx.createGain()..gain.value = 0.55;

    final waveLfo = ctx.createOscillator()
      ..type = 'sine'
      ..frequency.value = 0.11; // ~9-second natural ocean wave period.
    final waveLfoGain = ctx.createGain()..gain.value = 0.36;
    waveLfo.connect(waveLfoGain);
    waveLfoGain.connect(swellGain.gain);

    swellSrc.connect(swellFilter);
    swellFilter.connect(swellGain);
    swellGain.connect(outputGain);

    // Retreating high-frequency shore foam.
    final foamSrc = ctx.createBufferSource()
      ..buffer = pinkBuf
      ..loop = true;
    final foamFilter = ctx.createBiquadFilter()
      ..type = 'bandpass'
      ..frequency.value = 1350
      ..Q.value = 0.7;
    final foamGain = ctx.createGain()..gain.value = 0.24;

    final foamLfo = ctx.createOscillator()
      ..type = 'sine'
      ..frequency.value = 0.11;
    final foamLfoGain = ctx.createGain()..gain.value = 0.20;
    foamLfo.connect(foamLfoGain);
    foamLfoGain.connect(foamGain.gain);

    foamSrc.connect(foamFilter);
    foamFilter.connect(foamGain);
    foamGain.connect(outputGain);

    swellSrc.start();
    foamSrc.start();
    waveLfo.start();
    foamLfo.start();

    return _AmbientLayerHandle(
      gain: outputGain,
      stoppables: [swellSrc, foamSrc, waveLfo, foamLfo],
      extraNodes: [
        swellFilter,
        swellGain,
        waveLfoGain,
        foamFilter,
        foamGain,
        foamLfoGain,
      ],
    );
  }

  /// Forest Wind: dual slowly drifting stereo bandpass noise gusts.
  _AmbientLayerHandle _buildForestWind(
    web.AudioContext ctx,
    web.GainNode outputGain,
  ) {
    final pinkBuf = _getOrCreateNoiseBuffer(ctx, AmbientTrackIds.pinkNoise);

    final src1 = ctx.createBufferSource()
      ..buffer = pinkBuf
      ..loop = true;
    final filter1 = ctx.createBiquadFilter()
      ..type = 'bandpass'
      ..frequency.value = 340
      ..Q.value = 1.8;
    final gain1 = ctx.createGain()..gain.value = 0.55;
    final pan1 = ctx.createStereoPanner()..pan.value = -0.35;

    final lfoFreq1 = ctx.createOscillator()
      ..type = 'sine'
      ..frequency.value = 0.065;
    final lfoFreqDepth1 = ctx.createGain()..gain.value = 140;
    lfoFreq1.connect(lfoFreqDepth1);
    lfoFreqDepth1.connect(filter1.frequency);

    src1.connect(filter1);
    filter1.connect(gain1);
    gain1.connect(pan1);
    pan1.connect(outputGain);

    final src2 = ctx.createBufferSource()
      ..buffer = pinkBuf
      ..loop = true;
    final filter2 = ctx.createBiquadFilter()
      ..type = 'bandpass'
      ..frequency.value = 620
      ..Q.value = 2.0;
    final gain2 = ctx.createGain()..gain.value = 0.35;
    final pan2 = ctx.createStereoPanner()..pan.value = 0.35;

    final lfoFreq2 = ctx.createOscillator()
      ..type = 'sine'
      ..frequency.value = 0.095;
    final lfoFreqDepth2 = ctx.createGain()..gain.value = 210;
    lfoFreq2.connect(lfoFreqDepth2);
    lfoFreqDepth2.connect(filter2.frequency);

    src2.connect(filter2);
    filter2.connect(gain2);
    gain2.connect(pan2);
    pan2.connect(outputGain);

    src1.start();
    src2.start();
    lfoFreq1.start();
    lfoFreq2.start();

    return _AmbientLayerHandle(
      gain: outputGain,
      stoppables: [src1, src2, lfoFreq1, lfoFreq2],
      extraNodes: [
        filter1,
        gain1,
        pan1,
        lfoFreqDepth1,
        filter2,
        gain2,
        pan2,
        lfoFreqDepth2,
      ],
    );
  }

  /// Crackling Fireplace: warm hearth rumble + stochastic soft wood-pop crackles.
  _AmbientLayerHandle _buildFireplace(
    web.AudioContext ctx,
    web.GainNode outputGain,
  ) {
    final brownBuf = _getOrCreateNoiseBuffer(ctx, AmbientTrackIds.brownNoise);
    final whiteBuf = _getOrCreateNoiseBuffer(ctx, AmbientTrackIds.whiteNoise);

    // Warm low fire rumble.
    final hearthSrc = ctx.createBufferSource()
      ..buffer = brownBuf
      ..loop = true;
    final hearthFilter = ctx.createBiquadFilter()
      ..type = 'lowpass'
      ..frequency.value = 240;
    final hearthGain = ctx.createGain()..gain.value = 0.65;
    final flickerLfo = ctx.createOscillator()
      ..type = 'sine'
      ..frequency.value = 0.35;
    final flickerDepth = ctx.createGain()..gain.value = 0.14;
    flickerLfo.connect(flickerDepth);
    flickerDepth.connect(hearthGain.gain);

    hearthSrc.connect(hearthFilter);
    hearthFilter.connect(hearthGain);
    hearthGain.connect(outputGain);
    hearthSrc.start();
    flickerLfo.start();

    // Soft ember crackle bursts.
    final crackleSrc = ctx.createBufferSource()
      ..buffer = whiteBuf
      ..loop = true;
    final crackleFilter = ctx.createBiquadFilter()
      ..type = 'bandpass'
      ..frequency.value = 2600
      ..Q.value = 2.4;
    final crackleEnv = ctx.createGain()..gain.value = 0.0001;
    final cracklePan = ctx.createStereoPanner()..pan.value = 0.0;
    crackleSrc.connect(crackleFilter);
    crackleFilter.connect(crackleEnv);
    crackleEnv.connect(cracklePan);
    cracklePan.connect(outputGain);
    crackleSrc.start();

    final rng = math.Random();
    final crackleTimer = Timer.periodic(const Duration(milliseconds: 220), (_) {
      if (!_isRunning || rng.nextDouble() > 0.38) return;
      final now = ctx.currentTime;
      final popGain = 0.08 + rng.nextDouble() * 0.24;
      final freq = 1800 + rng.nextDouble() * 2600;
      crackleFilter.frequency.setValueAtTime(freq, now);
      cracklePan.pan.setValueAtTime((rng.nextDouble() * 0.9) - 0.45, now);
      crackleEnv.gain.cancelScheduledValues(now);
      crackleEnv.gain.setValueAtTime(0.0001, now);
      crackleEnv.gain.linearRampToValueAtTime(popGain, now + 0.004);
      crackleEnv.gain.exponentialRampToValueAtTime(0.0001, now + 0.032);
    });

    return _AmbientLayerHandle(
      gain: outputGain,
      stoppables: [hearthSrc, flickerLfo, crackleSrc],
      extraNodes: [
        hearthFilter,
        hearthGain,
        flickerDepth,
        crackleFilter,
        crackleEnv,
        cracklePan,
      ],
      timers: [crackleTimer],
    );
  }

  // ---------------------------------------------------------------------------
  // Headphone Play/Pause Button & Web Media Session Integration
  // ---------------------------------------------------------------------------

  void _ensureMediaAnchor() {
    if (_mediaAnchor != null) return;
    try {
      // Chrome for Android requires a >= 5 s media element to claim Audio Focus
      // and route Bluetooth/wired headphone Play/Pause buttons to Media Session.
      final wavBytes = SilentWavBuilder.buildSilentWav(durationSeconds: 6);
      final blob = web.Blob(
        <JSAny>[wavBytes.toJS].toJS,
        web.BlobPropertyBag(type: 'audio/wav'),
      );
      final url = web.URL.createObjectURL(blob);
      final audio = web.HTMLAudioElement()
        ..src = url
        ..loop = true
        ..preload = 'auto'
        ..muted = false
        ..volume = 1.0;

      // Sync OS-initiated pauses/resumes (e.g., headphone unplug, hardware media
      // key routed directly to `<audio>`, or incoming audio focus interruption).
      _anchorPauseListener = ((web.Event _) {
        if (_isSyncingAnchor) return;
        if (_isRunning) {
          _onPauseHandler?.call();
        }
      }).toJS;
      _anchorPlayListener = ((web.Event _) {
        if (_isSyncingAnchor) return;
        if (!_isRunning) {
          _onPlayHandler?.call();
        }
      }).toJS;

      audio.addEventListener('pause', _anchorPauseListener);
      audio.addEventListener('play', _anchorPlayListener);

      _anchorBlobUrl = url;
      _mediaAnchor = audio;
    } catch (_) {
      // Gracefully ignore on environments without HTMLAudioElement/Blob URLs.
    }
  }

  Future<void> _startMediaAnchor(MediaMetadataInfo metadata) async {
    _ensureMediaAnchor();
    _setMediaMetadata(metadata);
    final anchor = _mediaAnchor;
    if (anchor == null) return;

    _isSyncingAnchor = true;
    try {
      if (anchor.paused) {
        await anchor.play().toDart;
      }
    } catch (_) {
      // Autoplay policies may block if called outside a user gesture; Web Audio
      // still runs cleanly.
    } finally {
      _isSyncingAnchor = false;
    }
  }

  void _pauseMediaAnchor() {
    final anchor = _mediaAnchor;
    if (anchor == null) return;
    _isSyncingAnchor = true;
    try {
      if (!anchor.paused) {
        anchor.pause();
      }
    } catch (_) {
    } finally {
      _isSyncingAnchor = false;
    }
  }

  void _disposeMediaAnchor() {
    final anchor = _mediaAnchor;
    if (anchor != null) {
      if (_anchorPauseListener != null) {
        anchor.removeEventListener('pause', _anchorPauseListener);
      }
      if (_anchorPlayListener != null) {
        anchor.removeEventListener('play', _anchorPlayListener);
      }
      try {
        anchor.pause();
        anchor.src = '';
      } catch (_) {}
    }
    _mediaAnchor = null;
    _anchorPauseListener = null;
    _anchorPlayListener = null;

    final blobUrl = _anchorBlobUrl;
    if (blobUrl != null) {
      try {
        web.URL.revokeObjectURL(blobUrl);
      } catch (_) {}
    }
    _anchorBlobUrl = null;
  }

  void _bindMediaSessionHandlers() {
    try {
      final session = web.window.navigator.mediaSession;
      _jsPlayHandler = (() {
        _onPlayHandler?.call();
      }).toJS;
      _jsPauseHandler = (() {
        _onPauseHandler?.call();
      }).toJS;
      _jsStopHandler = (() {
        _onStopHandler?.call();
      }).toJS;

      session.setActionHandler('play', _jsPlayHandler);
      session.setActionHandler('pause', _jsPauseHandler);
      session.setActionHandler('stop', _jsStopHandler);
    } catch (_) {
      // Ignore unsupported actions on older browsers.
    }
  }

  void _unbindMediaSessionHandlers() {
    try {
      final session = web.window.navigator.mediaSession;
      session.setActionHandler('play', null);
      session.setActionHandler('pause', null);
      session.setActionHandler('stop', null);
      session.playbackState = 'none';
    } catch (_) {}
  }

  void _setMediaMetadata(MediaMetadataInfo metadata) {
    try {
      final base = web.document.baseURI;
      final icon192 = Uri.parse(base).resolve('icons/Icon-192.png').toString();
      final icon512 = Uri.parse(base).resolve('icons/Icon-512.png').toString();

      web.window.navigator.mediaSession.metadata = web.MediaMetadata(
        web.MediaMetadataInit(
          title: metadata.title,
          artist: metadata.artist,
          album: metadata.subtitle,
          artwork: <web.MediaImage>[
            web.MediaImage(src: icon192, sizes: '192x192', type: 'image/png'),
            web.MediaImage(src: icon512, sizes: '512x512', type: 'image/png'),
          ].toJS,
        ),
      );
    } catch (_) {}
  }

  void _setMediaPlaybackState(String state) {
    try {
      web.window.navigator.mediaSession.playbackState = state;
    } catch (_) {}
  }
}

class _AmbientLayerHandle {
  _AmbientLayerHandle({
    required this.gain,
    required this.stoppables,
    this.extraNodes = const [],
    this.timers = const [],
  });

  final web.GainNode gain;
  final List<web.AudioScheduledSourceNode> stoppables;
  final List<web.AudioNode> extraNodes;
  final List<Timer> timers;

  void dispose() {
    for (final timer in timers) {
      timer.cancel();
    }
    for (final src in stoppables) {
      try {
        src.stop();
        src.disconnect();
      } catch (_) {}
    }
    for (final node in extraNodes) {
      try {
        node.disconnect();
      } catch (_) {}
    }
    try {
      gain.disconnect();
    } catch (_) {}
  }
}
