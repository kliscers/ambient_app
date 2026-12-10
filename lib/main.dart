import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'audio/audio_engine.dart';
import 'audio/audio_engine_factory.dart';
import 'state/mixer_controller.dart';
import 'state/preset_repository.dart';
import 'ui/screens/home_screen.dart';
import 'ui/theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AmbientApp());
}

class AmbientApp extends StatefulWidget {
  const AmbientApp({
    super.key,
    this.audioEngine,
    this.presetRepository,
    this.autoFocusTimeout = MixerController.defaultAutoFocusTimeout,
  });

  /// Optional injection hooks for deterministic widget testing.
  final AudioEngine? audioEngine;
  final PresetRepository? presetRepository;
  final Duration? autoFocusTimeout;

  @override
  State<AmbientApp> createState() => _AmbientAppState();
}

class _AmbientAppState extends State<AmbientApp> {
  late final MixerController _controller;

  @override
  void initState() {
    super.initState();
    _controller = MixerController(
      engine: widget.audioEngine ?? createPlatformAudioEngine(),
      presetRepository: widget.presetRepository ?? PresetRepository(),
      autoFocusTimeout: widget.autoFocusTimeout,
    );
    unawaited(_controller.initialize());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final accent = accentColorForState(_controller.state);
        return MaterialApp(
          title: 'Ambient App',
          debugShowCheckedModeBanner: false,
          theme: buildAppTheme(accent),
          home: HomeScreen(controller: _controller),
        );
      },
    );
  }
}
