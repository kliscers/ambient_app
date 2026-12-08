/// Minimal, distraction-free Playing mode canvas with subtle breathing animation.
library;

import 'package:material_ui/material_ui.dart';

import '../../state/mixer_controller.dart';
import '../theme/app_theme.dart';
import 'playing_pulse_orb.dart';

/// Minimal playback screen shown while listening to a session.
class MinimalPlayingView extends StatelessWidget {
  const MinimalPlayingView({super.key, required this.controller});

  final MixerController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final accent = accentColorForState(state);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Column(
          children: [
            // Discreet top bar: optional sleep timer chip + Configure toggle.
            Row(
              children: [
                if (state.remainingTime != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surface.withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.bedtime_outlined, size: 14, color: accent),
                        const SizedBox(width: 6),
                        Text(
                          _formatDuration(state.remainingTime!),
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                const Spacer(),
                TextButton.icon(
                  onPressed: () => controller.setMinimalView(false),
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('Configure'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.textSecondary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: const BorderSide(color: AppColors.border),
                    ),
                  ),
                ),
              ],
            ),

            // Calm centered orb + minimal session label.
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PlayingPulseOrb(
                        isPlaying: state.isPlaying,
                        accentColor: accent,
                        onPressed: () => controller.togglePlayPause(),
                      ),
                      const SizedBox(height: 28),
                      Text(
                        state.activePresetName,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        state.isPaused
                            ? 'Paused · ${state.subtitleSummary}'
                            : state.isFadingOut
                            ? 'Fading out…'
                            : state.subtitleSummary,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Minimal bottom master volume + stop control.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.volume_down_rounded,
                        size: 20,
                        color: AppColors.textMuted,
                      ),
                      Expanded(
                        child: Slider(
                          value: state.masterVolume,
                          onChanged: controller.setMasterVolume,
                        ),
                      ),
                      const Icon(
                        Icons.volume_up_rounded,
                        size: 20,
                        color: AppColors.textMuted,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  TextButton(
                    onPressed: () => controller.stop(),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.textMuted,
                    ),
                    child: const Text('Stop Session'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _formatDuration(Duration duration) {
    final totalSeconds = duration.inSeconds.clamp(0, 86400);
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }
}
