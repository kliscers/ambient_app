import 'package:ambient_app/main.dart';
import 'package:ambient_app/state/preset_repository.dart';
import 'package:ambient_app/ui/widgets/playing_pulse_orb.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mixer_controller_test.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'transitions from Configuring to Minimal Playing view and syncs headphone pause',
    (WidgetTester tester) async {
      final engine = FakeAudioEngine();

      await tester.binding.setSurfaceSize(const Size(1280, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        AmbientApp(audioEngine: engine, presetRepository: PresetRepository()),
      );
      await tester.pumpAndSettle();

      // Configuring view displays core mixer sections including white & pink noise.
      expect(find.text('Ambient App'), findsOneWidget);
      expect(find.text('Binaural Beats'), findsOneWidget);
      expect(find.text('Ambient & Noise Mixer'), findsOneWidget);
      expect(find.text('White Noise'), findsOneWidget);
      expect(find.text('Pink Noise'), findsOneWidget);
      expect(find.text('Brown Noise'), findsOneWidget);

      // Start playback -> transitions into Minimal Playing view with pulse orb.
      await tester.tap(find.text('Start Session'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(PlayingPulseOrb), findsOneWidget);
      expect(find.text('Configure'), findsOneWidget);
      expect(engine.startCalls, 1);

      // Pressing headphone Play/Pause button pauses playback and updates UI.
      engine.simulateHeadphonePause();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('Paused'), findsOneWidget);
      expect(engine.pauseCalls, 1);

      // Return to Configuring view cleanly.
      await tester.tap(find.text('Configure'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Binaural Beats'), findsOneWidget);
    },
  );

  testWidgets('renders cleanly on phone viewport without overflow', (
    WidgetTester tester,
  ) async {
    final engine = FakeAudioEngine();

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      AmbientApp(audioEngine: engine, presetRepository: PresetRepository()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ambient App'), findsOneWidget);
    expect(find.text('Play'), findsOneWidget);
  });

  testWidgets(
    'auto-switches from Configuring to Focus View after inactivity while playing',
    (WidgetTester tester) async {
      final engine = FakeAudioEngine();

      await tester.binding.setSurfaceSize(const Size(1280, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        AmbientApp(
          audioEngine: engine,
          presetRepository: PresetRepository(),
          autoFocusTimeout: const Duration(seconds: 60),
        ),
      );
      await tester.pumpAndSettle();

      // Start playback, then open Configure while audio keeps playing.
      await tester.tap(find.text('Start Session'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(PlayingPulseOrb), findsOneWidget);

      await tester.tap(find.text('Configure'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Binaural Beats'), findsOneWidget);

      // Interact after 40 seconds -> timer resets, stays in Configuring view.
      await tester.pump(const Duration(seconds: 40));
      await tester.tap(find.text('Ambient App'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 40));
      expect(find.text('Binaural Beats'), findsOneWidget);

      // Remaining 20+ seconds without interaction -> automatically enters Focus View.
      await tester.pump(const Duration(seconds: 21));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(PlayingPulseOrb), findsOneWidget);
    },
  );
}
