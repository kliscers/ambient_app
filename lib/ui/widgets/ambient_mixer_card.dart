/// Multi-layer ambient soundscape & colored noise mixer card.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/ambient_track.dart';
import '../../state/mixer_controller.dart';
import '../theme/app_theme.dart';

class AmbientMixerCard extends StatelessWidget {
  const AmbientMixerCard({super.key, required this.controller});

  final MixerController controller;

  @override
  Widget build(BuildContext context) {
    final natureTracks = kAmbientTracks
        .where((t) => t.category == AmbientCategory.nature)
        .toList(growable: false);
    final noiseTracks = kAmbientTracks
        .where((t) => t.category == AmbientCategory.noise)
        .toList(growable: false);

    final activeCount = controller.state.activeAmbientNames.length;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.waves_rounded,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Ambient & Noise Mixer',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (activeCount > 0) ...[
                  const SizedBox(width: 8),
                  Text(
                    '$activeCount active',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            _SectionHeader(title: AmbientCategory.nature.label),
            const SizedBox(height: 8),
            for (final track in natureTracks)
              _AmbientTrackTile(
                track: track,
                volume: controller.state.volumeForTrack(track.id),
                accent: accentColorForState(controller.state),
                onToggle: () => controller.toggleAmbientTrack(track.id),
                onVolumeChanged: (v) =>
                    controller.setAmbientVolume(track.id, v),
              ),
            const SizedBox(height: 14),
            _SectionHeader(title: AmbientCategory.noise.label),
            const SizedBox(height: 8),
            for (final track in noiseTracks)
              _AmbientTrackTile(
                track: track,
                volume: controller.state.volumeForTrack(track.id),
                accent: accentColorForState(controller.state),
                onToggle: () => controller.toggleAmbientTrack(track.id),
                onVolumeChanged: (v) =>
                    controller.setAmbientVolume(track.id, v),
              ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title.toUpperCase(),
      style: const TextStyle(
        color: AppColors.textMuted,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.0,
      ),
    );
  }
}

class _AmbientTrackTile extends StatelessWidget {
  const _AmbientTrackTile({
    required this.track,
    required this.volume,
    required this.accent,
    required this.onToggle,
    required this.onVolumeChanged,
  });

  final AmbientTrack track;
  final double volume;
  final Color accent;
  final VoidCallback onToggle;
  final ValueChanged<double> onVolumeChanged;

  @override
  Widget build(BuildContext context) {
    final isActive = volume > 0.001;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      decoration: BoxDecoration(
        color: isActive
            ? accent.withValues(alpha: 0.09)
            : AppColors.surfaceElevated.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isActive
              ? accent.withValues(alpha: 0.45)
              : AppColors.border.withValues(alpha: 0.7),
        ),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onToggle,
            child: Row(
              children: [
                Icon(
                  _iconForTrack(track.id),
                  size: 20,
                  color: isActive ? accent : AppColors.textMuted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.name,
                        style: TextStyle(
                          color: isActive
                              ? AppColors.textPrimary
                              : AppColors.textSecondary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        track.subtitle,
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  isActive ? '${(volume * 100).round()}%' : 'Off',
                  style: TextStyle(
                    color: isActive ? accent : AppColors.textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          Slider(value: volume, min: 0.0, max: 1.0, onChanged: onVolumeChanged),
        ],
      ),
    );
  }

  static IconData _iconForTrack(String trackId) {
    switch (trackId) {
      case AmbientTrackIds.steadyRain:
        return Icons.water_drop_outlined;
      case AmbientTrackIds.distantThunder:
        return Icons.thunderstorm_outlined;
      case AmbientTrackIds.oceanWaves:
        return Icons.waves_rounded;
      case AmbientTrackIds.forestWind:
        return Icons.air_rounded;
      case AmbientTrackIds.cracklingFireplace:
        return Icons.local_fire_department_outlined;
      case AmbientTrackIds.whiteNoise:
        return Icons.blur_on_rounded;
      case AmbientTrackIds.pinkNoise:
        return Icons.grain_rounded;
      case AmbientTrackIds.brownNoise:
        return Icons.graphic_eq_rounded;
      default:
        return Icons.audiotrack_rounded;
    }
  }
}
