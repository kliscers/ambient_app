/// Native Android implementation of [AudioEngine] bridged via MethodChannel
/// to `AmbientPlaybackService` (Foreground Service + AudioTrack DSP + MediaSession).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/binaural_params.dart';
import 'audio_engine.dart';
import 'audio_engine_stub.dart';

/// Factory resolved via conditional imports in `audio_engine_factory.dart` on IO targets.
AudioEngine createPlatformAudioEngine() {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return AndroidAudioEngine();
  }
  return StubAudioEngine();
}

/// Bridges Dart audio controls to Android's native Foreground Media Service.
class AndroidAudioEngine implements AudioEngine {
  AndroidAudioEngine({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.kliscers.ambient_app/audio';

  final MethodChannel _channel;

  MediaActionCallback? _onPlayHandler;
  MediaActionCallback? _onPauseHandler;
  MediaActionCallback? _onStopHandler;
  bool _initialized = false;

  @override
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler(_handleNativeCall);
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
  }

  Future<Object?> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'onMediaPlay':
        _onPlayHandler?.call();
      case 'onMediaPause':
        _onPauseHandler?.call();
      case 'onMediaStop':
        _onStopHandler?.call();
    }
    return null;
  }

  @override
  Future<void> start({
    required BinauralParams binaural,
    required Map<String, double> ambientVolumes,
    required double masterVolume,
    required MediaMetadataInfo mediaMetadata,
  }) async {
    await initialize();
    await _invokeSafe('start', {
      'binaural': binaural.toJson(),
      'ambientVolumes': ambientVolumes,
      'masterVolume': masterVolume.clamp(0.0, 1.0),
      'title': mediaMetadata.title,
      'subtitle': mediaMetadata.subtitle,
      'artist': mediaMetadata.artist,
    });
  }

  @override
  Future<void> pause({
    Duration fadeOut = const Duration(milliseconds: 200),
  }) async {
    await _invokeSafe('pause', {'fadeOutMs': fadeOut.inMilliseconds});
  }

  @override
  Future<void> resume({
    required BinauralParams binaural,
    required Map<String, double> ambientVolumes,
    required double masterVolume,
    required MediaMetadataInfo mediaMetadata,
  }) async {
    await initialize();
    await _invokeSafe('resume', {
      'binaural': binaural.toJson(),
      'ambientVolumes': ambientVolumes,
      'masterVolume': masterVolume.clamp(0.0, 1.0),
      'title': mediaMetadata.title,
      'subtitle': mediaMetadata.subtitle,
      'artist': mediaMetadata.artist,
    });
  }

  @override
  Future<void> stop({
    Duration fadeOut = const Duration(milliseconds: 200),
  }) async {
    await _invokeSafe('stop', {'fadeOutMs': fadeOut.inMilliseconds});
  }

  @override
  void updateBinaural(BinauralParams params) {
    _invokeFireAndForget('updateBinaural', params.toJson());
  }

  @override
  void updateAmbientVolume(String trackId, double volume) {
    _invokeFireAndForget('updateAmbientVolume', {
      'trackId': trackId,
      'volume': volume.clamp(0.0, 1.0),
    });
  }

  @override
  void updateMasterVolume(double volume) {
    _invokeFireAndForget('updateMasterVolume', {
      'volume': volume.clamp(0.0, 1.0),
    });
  }

  @override
  void updateMediaMetadata(MediaMetadataInfo metadata) {
    _invokeFireAndForget('updateMediaMetadata', {
      'title': metadata.title,
      'subtitle': metadata.subtitle,
      'artist': metadata.artist,
    });
  }

  @override
  Future<void> fadeOutAndStop(Duration duration) async {
    await _invokeSafe('fadeOutAndStop', {
      'durationMs': duration.inMilliseconds,
    });
  }

  @override
  Future<void> dispose() async {
    _channel.setMethodCallHandler(null);
    _onPlayHandler = null;
    _onPauseHandler = null;
    _onStopHandler = null;
  }

  Future<void> _invokeSafe(String method, Map<String, Object?> args) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Gracefully ignore in headless tests where platform channel isn't bound.
    } catch (_) {}
  }

  void _invokeFireAndForget(String method, Map<String, Object?> args) {
    _invokeSafe(method, args);
  }
}
