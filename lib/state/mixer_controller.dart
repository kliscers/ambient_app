/// Lightweight ChangeNotifier controller coordinating playback, presets,
/// sleep timer fade-out, and headphone/OS media button synchronization.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../audio/audio_engine.dart';
import '../domain/binaural_params.dart';
import '../domain/mixer_state.dart';
import '../domain/preset.dart';
import 'preset_repository.dart';

/// Coordinates mixer state, local persistence, sleep timer, and [AudioEngine].
class MixerController extends ChangeNotifier {
  MixerController({
    required this._engine,
    required this._presetRepository,
    this._prefs,
    this.autoFocusTimeout = defaultAutoFocusTimeout,
  });

  static const String _lastMixKey = 'ambient_app_last_mix_v1';
  static const Duration _sleepFadeDuration = Duration(seconds: 15);
  static const Duration defaultAutoFocusTimeout = Duration(minutes: 1);

  final AudioEngine _engine;
  final PresetRepository _presetRepository;
  final Duration? autoFocusTimeout;
  SharedPreferences? _prefs;

  MixerState _state = MixerState.initial();
  List<AppPreset> _customPresets = const [];
  Timer? _sleepTicker;
  Timer? _autoFocusTimer;
  bool _initialized = false;
  bool _disposed = false;

  MixerState get state => _state;
  List<AppPreset> get builtInPresets => kBuiltInPresets;
  List<AppPreset> get customPresets => _customPresets;
  List<AppPreset> get allPresets => [...kBuiltInPresets, ..._customPresets];

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    await _engine.initialize();
    _engine.setMediaActionHandlers(
      onPlay: () => unawaited(play()),
      onPause: () => unawaited(pause()),
      onStop: () => unawaited(stop()),
    );

    _customPresets = await _presetRepository.loadCustomPresets();
    await _restoreLastMix();
    _safeNotify();
  }

  /// Starts or resumes playback and transitions into the minimal Playing view.
  Future<void> play({bool enterMinimalView = true}) async {
    if (_state.isPlaying) return;

    // If user muted every layer and presses Play, gently re-enable binaural so
    // playback produces sound instead of confusing silence.
    if (!_state.hasActiveSound) {
      _state = _state.copyWith(
        binaural: _state.binaural.copyWith(enabled: true, volume: 0.35),
      );
    }

    final wasPaused = _state.isPaused;
    final remaining = _state.remainingTime ?? _state.timerDuration;

    _state = _state.copyWith(
      status: PlaybackStatus.playing,
      remainingTime: remaining,
      isFadingOut: false,
      isMinimalView: enterMinimalView ? true : _state.isMinimalView,
    );
    _syncAutoFocusTimer();
    _safeNotify();

    final metadata = _buildMediaMetadata();
    if (wasPaused) {
      await _engine.resume(
        binaural: _state.binaural,
        ambientVolumes: _state.ambientVolumes,
        masterVolume: _state.masterVolume,
        mediaMetadata: metadata,
      );
    } else {
      await _engine.start(
        binaural: _state.binaural,
        ambientVolumes: _state.ambientVolumes,
        masterVolume: _state.masterVolume,
        mediaMetadata: metadata,
      );
    }

    _startSleepTickerIfNeeded();
  }

  /// Pauses playback cleanly (can be triggered by UI or headphone Play/Pause button).
  Future<void> pause() async {
    if (!_state.isPlaying) return;
    _cancelSleepTicker();
    _cancelAutoFocusTimer();
    _state = _state.copyWith(status: PlaybackStatus.paused, isFadingOut: false);
    _safeNotify();
    await _engine.pause();
  }

  /// Toggles between playing and paused states.
  Future<void> togglePlayPause() async {
    if (_state.isPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  /// Stops playback and resets any active sleep timer countdown.
  Future<void> stop() async {
    _cancelSleepTicker();
    _cancelAutoFocusTimer();
    _state = _state.copyWith(
      status: PlaybackStatus.stopped,
      remainingTime: _state.timerDuration,
      isFadingOut: false,
      isMinimalView: false,
    );
    _safeNotify();
    await _engine.stop();
  }

  /// Switches between the full Configuring view and Minimal Playing view.
  void setMinimalView(bool minimal) {
    if (_state.isMinimalView == minimal) return;
    _state = _state.copyWith(isMinimalView: minimal);
    _syncAutoFocusTimer();
    _safeNotify();
  }

  /// Resets the inactivity timer that automatically returns to Focus View while playing.
  void recordUserInteraction() {
    if (_disposed || !_state.isPlaying || _state.isMinimalView) return;
    _resetAutoFocusTimer();
  }

  /// Applies a built-in or custom preset immediately (smoothly updating live audio).
  void applyPreset(AppPreset preset) {
    recordUserInteraction();
    final nextAmbient = Map<String, double>.unmodifiable(preset.ambientVolumes);
    final prevTracks = _state.ambientVolumes.keys.toSet();
    final nextTracks = nextAmbient.keys.toSet();

    _state = _state.copyWith(
      binaural: preset.binaural,
      ambientVolumes: nextAmbient,
      activePresetId: preset.id,
      activePresetName: preset.name,
    );
    _safeNotify();

    if (_state.isPlaying) {
      _engine.updateBinaural(preset.binaural);
      for (final trackId in {...prevTracks, ...nextTracks}) {
        _engine.updateAmbientVolume(trackId, nextAmbient[trackId] ?? 0.0);
      }
      _engine.updateMediaMetadata(_buildMediaMetadata());
    }
    unawaited(_persistLastMix());
  }

  void setBinauralEnabled(bool enabled) {
    final nextVolume = enabled && _state.binaural.volume <= 0.0
        ? BinauralParams.defaultVolume
        : _state.binaural.volume;
    _updateBinaural(
      _state.binaural.copyWith(enabled: enabled, volume: nextVolume),
    );
  }

  void setCarrierHz(double hz) {
    _updateBinaural(_state.binaural.copyWith(carrierHz: hz));
  }

  void setBeatHz(double hz) {
    // Snap cleanly to 0.5 Hz increments.
    final snapped = (hz * 2).round() / 2.0;
    _updateBinaural(_state.binaural.copyWith(beatHz: snapped));
  }

  void setBinauralVolume(double volume) {
    _updateBinaural(
      _state.binaural.copyWith(
        enabled: volume > 0 ? true : _state.binaural.enabled,
        volume: volume,
      ),
    );
  }

  void _updateBinaural(BinauralParams next) {
    recordUserInteraction();
    _state = _state.copyWith(
      binaural: next,
      clearActivePresetId: true,
      activePresetName: 'Custom Mix',
    );
    _safeNotify();

    if (_state.isPlaying) {
      _engine.updateBinaural(next);
      _engine.updateMediaMetadata(_buildMediaMetadata());
    }
    unawaited(_persistLastMix());
  }

  void setAmbientVolume(String trackId, double volume) {
    recordUserInteraction();
    final clamped = volume.clamp(0.0, 1.0);
    final updated = Map<String, double>.from(_state.ambientVolumes);
    if (clamped <= 0.001) {
      updated.remove(trackId);
    } else {
      updated[trackId] = clamped;
    }

    _state = _state.copyWith(
      ambientVolumes: Map<String, double>.unmodifiable(updated),
      clearActivePresetId: true,
      activePresetName: 'Custom Mix',
    );
    _safeNotify();

    if (_state.isPlaying) {
      _engine.updateAmbientVolume(trackId, clamped);
      _engine.updateMediaMetadata(_buildMediaMetadata());
    }
    unawaited(_persistLastMix());
  }

  void toggleAmbientTrack(String trackId) {
    final current = _state.volumeForTrack(trackId);
    setAmbientVolume(trackId, current > 0.0 ? 0.0 : 0.45);
  }

  void setMasterVolume(double volume) {
    recordUserInteraction();
    final clamped = volume.clamp(0.0, 1.0);
    _state = _state.copyWith(masterVolume: clamped);
    _safeNotify();

    if (_state.isPlaying && !_state.isFadingOut) {
      _engine.updateMasterVolume(clamped);
    }
    unawaited(_persistLastMix());
  }

  /// Sets or clears (`null` = continuous) the session sleep timer.
  void setSleepTimer(Duration? duration) {
    recordUserInteraction();
    _cancelSleepTicker();
    if (duration == null || duration <= Duration.zero) {
      _state = _state.copyWith(clearTimer: true, isFadingOut: false);
    } else {
      _state = _state.copyWith(
        timerDuration: duration,
        remainingTime: duration,
        isFadingOut: false,
      );
      if (_state.isPlaying) {
        _startSleepTickerIfNeeded();
      }
    }
    _safeNotify();
  }

  /// Saves the current mix as a named custom preset in local storage.
  Future<AppPreset> saveCurrentAsPreset({
    required String name,
    String description = '',
  }) async {
    recordUserInteraction();
    final trimmedName = name.trim().isEmpty ? 'Custom Mix' : name.trim();
    final preset = AppPreset(
      id: 'custom_${DateTime.now().microsecondsSinceEpoch}',
      name: trimmedName,
      description: description.trim(),
      binaural: _state.binaural,
      ambientVolumes: _state.ambientVolumes,
      isBuiltIn: false,
    );
    _customPresets = [..._customPresets, preset];
    _state = _state.copyWith(
      activePresetId: preset.id,
      activePresetName: preset.name,
    );
    _safeNotify();

    await _presetRepository.saveCustomPresets(_customPresets);
    if (_state.isPlaying) {
      _engine.updateMediaMetadata(_buildMediaMetadata());
    }
    return preset;
  }

  /// Deletes a saved custom preset by [id].
  Future<void> deleteCustomPreset(String id) async {
    recordUserInteraction();
    _customPresets = _customPresets
        .where((p) => p.id != id)
        .toList(growable: false);
    if (_state.activePresetId == id) {
      _state = _state.copyWith(
        clearActivePresetId: true,
        activePresetName: 'Custom Mix',
      );
    }
    _safeNotify();
    await _presetRepository.saveCustomPresets(_customPresets);
  }

  // ---------------------------------------------------------------------------
  // Auto-Focus View Inactivity Timer
  // ---------------------------------------------------------------------------

  void _syncAutoFocusTimer() {
    if (_state.isPlaying && !_state.isMinimalView) {
      _resetAutoFocusTimer();
    } else {
      _cancelAutoFocusTimer();
    }
  }

  void _resetAutoFocusTimer() {
    _cancelAutoFocusTimer();
    final timeout = autoFocusTimeout;
    if (_disposed || timeout == null || timeout <= Duration.zero) return;
    if (!_state.isPlaying || _state.isMinimalView) return;

    _autoFocusTimer = Timer(timeout, () {
      if (_disposed || !_state.isPlaying || _state.isMinimalView) return;
      _state = _state.copyWith(isMinimalView: true);
      _safeNotify();
    });
  }

  void _cancelAutoFocusTimer() {
    _autoFocusTimer?.cancel();
    _autoFocusTimer = null;
  }

  // ---------------------------------------------------------------------------
  // Sleep Timer & Fade-Out
  // ---------------------------------------------------------------------------

  void _startSleepTickerIfNeeded() {
    _cancelSleepTicker();
    final remaining = _state.remainingTime;
    if (!_state.isPlaying || remaining == null) return;

    _sleepTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      final current = _state.remainingTime;
      if (!_state.isPlaying || current == null) {
        _cancelSleepTicker();
        return;
      }

      final next = current - const Duration(seconds: 1);
      if (next <= Duration.zero) {
        _cancelSleepTicker();
        unawaited(_finishSleepTimer());
        return;
      }

      final shouldFade = !_state.isFadingOut && next <= _sleepFadeDuration;
      _state = _state.copyWith(
        remainingTime: next,
        isFadingOut: _state.isFadingOut || shouldFade,
      );
      _safeNotify();

      if (shouldFade) {
        unawaited(_engine.fadeOutAndStop(next));
      }
    });
  }

  Future<void> _finishSleepTimer() async {
    _cancelAutoFocusTimer();
    final wasAlreadyFading = _state.isFadingOut;
    _state = _state.copyWith(
      status: PlaybackStatus.stopped,
      remainingTime: _state.timerDuration,
      isFadingOut: false,
    );
    _safeNotify();
    if (!wasAlreadyFading) {
      await _engine.stop();
    }
  }

  void _cancelSleepTicker() {
    _sleepTicker?.cancel();
    _sleepTicker = null;
  }

  // ---------------------------------------------------------------------------
  // Persistence & Helpers
  // ---------------------------------------------------------------------------

  MediaMetadataInfo _buildMediaMetadata() {
    return MediaMetadataInfo(
      title: _state.activePresetName,
      subtitle: _state.subtitleSummary,
    );
  }

  Future<void> _persistLastMix() async {
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      final payload = jsonEncode({
        'binaural': _state.binaural.toJson(),
        'ambientVolumes': _state.ambientVolumes,
        'masterVolume': _state.masterVolume,
        'activePresetId': _state.activePresetId,
        'activePresetName': _state.activePresetName,
      });
      await prefs.setString(_lastMixKey, payload);
    } catch (_) {}
  }

  Future<void> _restoreLastMix() async {
    try {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      final raw = prefs.getString(_lastMixKey);
      if (raw == null || raw.isEmpty) return;

      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final map = Map<String, Object?>.from(decoded);

      final binauralRaw = map['binaural'];
      final binaural = binauralRaw is Map
          ? BinauralParams.fromJson(Map<String, Object?>.from(binauralRaw))
          : _state.binaural;

      final ambientRaw = map['ambientVolumes'];
      final ambientVolumes = <String, double>{};
      if (ambientRaw is Map) {
        for (final entry in ambientRaw.entries) {
          final v = (entry.value as num?)?.toDouble();
          if (v != null && v > 0.001) {
            ambientVolumes[entry.key.toString()] = v.clamp(0.0, 1.0);
          }
        }
      }

      final master =
          (map['masterVolume'] as num?)?.toDouble() ?? _state.masterVolume;
      final presetId = map['activePresetId'] as String?;
      final presetName =
          (map['activePresetName'] as String?) ?? _state.activePresetName;

      _state = _state.copyWith(
        binaural: binaural,
        ambientVolumes: Map<String, double>.unmodifiable(ambientVolumes),
        masterVolume: master,
        activePresetId: presetId,
        clearActivePresetId: presetId == null,
        activePresetName: presetName,
      );
    } catch (_) {}
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelSleepTicker();
    _cancelAutoFocusTimer();
    unawaited(_engine.dispose());
    super.dispose();
  }
}
