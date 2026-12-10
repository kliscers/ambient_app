/// Primary responsive screen transitioning smoothly between Configuring Mode
/// and Minimal Playing Mode.
library;

import 'package:material_ui/material_ui.dart';

import '../../state/mixer_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/ambient_mixer_card.dart';
import '../widgets/binaural_card.dart';
import '../widgets/info_sheet.dart';
import '../widgets/minimal_playing_view.dart';
import '../widgets/presets_card.dart';
import '../widgets/sleep_timer_bar.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller});

  final MixerController controller;

  static const double _wideBreakpoint = 860.0;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final state = controller.state;
        return Scaffold(
          body: AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: state.isMinimalView
                ? MinimalPlayingView(
                    key: const ValueKey('minimal_playing'),
                    controller: controller,
                  )
                : _ConfiguringView(
                    key: const ValueKey('configuring'),
                    controller: controller,
                  ),
          ),
        );
      },
    );
  }
}

class _ConfiguringView extends StatelessWidget {
  const _ConfiguringView({super.key, required this.controller});

  final MixerController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final accent = accentColorForState(state);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => controller.recordUserInteraction(),
      onPointerMove: (_) => controller.recordUserInteraction(),
      onPointerSignal: (_) => controller.recordUserInteraction(),
      child: SafeArea(
        child: Column(
          children: [
            // Top header bar.
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 14, 8),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.55),
                          blurRadius: 10,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'Ambient App',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const Spacer(),
                  if (state.isPlaying || state.isPaused)
                    TextButton.icon(
                      onPressed: () => controller.setMinimalView(true),
                      icon: const Icon(Icons.visibility_outlined, size: 17),
                      label: const Text('Focus View'),
                      style: TextButton.styleFrom(foregroundColor: accent),
                    ),
                  IconButton(
                    tooltip: 'Brainwave Guide & Licenses',
                    onPressed: () => showAppInfoSheet(context),
                    icon: const Icon(
                      Icons.info_outline_rounded,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),

            // Responsive body: single column on phone, two-column on Chromebook/desktop.
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide =
                      constraints.maxWidth >= HomeScreen._wideBreakpoint;
                  if (isWide) {
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1120),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 5,
                                child: Column(
                                  children: [
                                    BinauralCard(controller: controller),
                                    const SizedBox(height: 16),
                                    SleepTimerBar(controller: controller),
                                    const SizedBox(height: 16),
                                    PresetsCard(controller: controller),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                flex: 5,
                                child: AmbientMixerCard(controller: controller),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }

                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    child: Column(
                      children: [
                        PresetsCard(controller: controller),
                        const SizedBox(height: 14),
                        BinauralCard(controller: controller),
                        const SizedBox(height: 14),
                        AmbientMixerCard(controller: controller),
                        const SizedBox(height: 14),
                        SleepTimerBar(controller: controller),
                      ],
                    ),
                  );
                },
              ),
            ),

            // Pinned bottom playback bar for immediate start/pause & master volume.
            _BottomPlaybackBar(controller: controller),
          ],
        ),
      ),
    );
  }
}

class _BottomPlaybackBar extends StatelessWidget {
  const _BottomPlaybackBar({required this.controller});

  final MixerController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final accent = accentColorForState(state);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 480;
              return Row(
                children: [
                  FilledButton.icon(
                    onPressed: () => controller.togglePlayPause(),
                    icon: Icon(
                      state.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                    label: Text(
                      state.isPlaying
                          ? 'Pause'
                          : state.isPaused
                          ? 'Resume'
                          : (compact ? 'Play' : 'Start Session'),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: const Color(0xFF071018),
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 16 : 20,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          state.activePresetName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          state.subtitleSummary,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!compact) ...[
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 140,
                      child: Row(
                        children: [
                          const Icon(
                            Icons.volume_up_rounded,
                            size: 18,
                            color: AppColors.textMuted,
                          ),
                          Expanded(
                            child: Slider(
                              value: state.masterVolume,
                              onChanged: controller.setMasterVolume,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
