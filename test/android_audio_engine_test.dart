import 'package:ambient_app/audio/android_audio_engine.dart';
import 'package:ambient_app/audio/audio_engine.dart';
import 'package:ambient_app/domain/ambient_track.dart';
import 'package:ambient_app/domain/binaural_params.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(AndroidAudioEngine.channelName);
  late List<MethodCall> recordedCalls;

  setUp(() {
    recordedCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          recordedCalls.add(call);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'forwards start, updates, pause, resume, and fadeOut to native channel',
    () async {
      final engine = AndroidAudioEngine(channel: channel);
      await engine.initialize();

      const metadata = MediaMetadataInfo(
        title: 'Deep Sleep',
        subtitle: '2.5 Hz Delta · Steady Rain',
      );
      const binaural = BinauralParams(
        enabled: true,
        carrierHz: 180.0,
        beatHz: 2.5,
        volume: 0.30,
      );

      await engine.start(
        binaural: binaural,
        ambientVolumes: const {AmbientTrackIds.steadyRain: 0.45},
        masterVolume: 0.70,
        mediaMetadata: metadata,
      );
      engine.updateBinaural(binaural.copyWith(beatHz: 4.0));
      engine.updateAmbientVolume(AmbientTrackIds.oceanWaves, 0.55);
      engine.updateMasterVolume(0.60);
      await engine.pause(fadeOut: const Duration(milliseconds: 150));
      await engine.resume(
        binaural: binaural,
        ambientVolumes: const {AmbientTrackIds.oceanWaves: 0.55},
        masterVolume: 0.60,
        mediaMetadata: metadata,
      );
      await engine.fadeOutAndStop(const Duration(seconds: 15));

      expect(recordedCalls.map((c) => c.method).toList(), [
        'start',
        'updateBinaural',
        'updateAmbientVolume',
        'updateMasterVolume',
        'pause',
        'resume',
        'fadeOutAndStop',
      ]);

      final startArgs = Map<String, Object?>.from(
        recordedCalls.first.arguments as Map,
      );
      expect(startArgs['title'], 'Deep Sleep');
      expect(startArgs['masterVolume'], 0.70);

      await engine.dispose();
    },
  );

  test(
    'dispatches native headphone play/pause/stop events to Dart callbacks',
    () async {
      final engine = AndroidAudioEngine(channel: channel);
      var plays = 0;
      var pauses = 0;
      var stops = 0;

      engine.setMediaActionHandlers(
        onPlay: () => plays++,
        onPause: () => pauses++,
        onStop: () => stops++,
      );
      await engine.initialize();

      Future<void> simulateNative(String method) async {
        final codec = const StandardMethodCodec();
        final data = codec.encodeMethodCall(MethodCall(method));
        await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .handlePlatformMessage(channel.name, data, (_) {});
      }

      await simulateNative('onMediaPause');
      await simulateNative('onMediaPlay');
      await simulateNative('onMediaStop');

      expect(pauses, 1);
      expect(plays, 1);
      expect(stops, 1);

      await engine.dispose();
    },
  );
}
