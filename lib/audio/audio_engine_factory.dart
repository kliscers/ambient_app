/// Conditional platform export selecting WebAudioEngine on Web, AndroidAudioEngine
/// on Android (IO), and StubAudioEngine elsewhere.
///
/// Ensures `package:web` and `dart:js_interop` never leak into Android or VM targets.
library;

export 'audio_engine_stub.dart'
    if (dart.library.js_interop) 'web_audio_engine.dart'
    if (dart.library.io) 'android_audio_engine.dart';
