/// Conditional platform export selecting WebAudioEngine on Web and Stub/Native elsewhere.
///
/// Ensures `package:web` and `dart:js_interop` never leak into Android or VM targets.
library;

export 'audio_engine_stub.dart'
    if (dart.library.js_interop) 'web_audio_engine.dart';
