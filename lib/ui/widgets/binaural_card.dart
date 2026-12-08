/// Configuring-mode card for binaural beat carrier, beat frequency, and gain.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/binaural_params.dart';
import '../../state/mixer_controller.dart';
import '../theme/app_theme.dart';

class BinauralCard extends StatelessWidget {
  const BinauralCard({super.key, required this.controller});

  final MixerController controller;

  @override
  Widget build(BuildContext context) {
    final params = controller.state.binaural;
    final bandColor = accentColorForBand(params.band);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.graphic_eq_rounded,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Binaural Beats',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (params.enabled)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: bandColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: bandColor.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            '${params.band.label} · ${params.beatHz.toStringAsFixed(1)} Hz',
                            style: TextStyle(
                              color: bandColor,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Switch(
                  value: params.enabled,
                  onChanged: controller.setBinauralEnabled,
                ),
              ],
            ),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: params.enabled ? 1.0 : 0.4,
              child: IgnorePointer(
                ignoring: !params.enabled,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 16),
                    _LabeledSlider(
                      label: 'Carrier Frequency',
                      valueText: '${params.carrierHz.round()} Hz',
                      value: params.carrierHz,
                      min: BinauralParams.minCarrierHz,
                      max: BinauralParams.maxCarrierHz,
                      divisions: 400,
                      onChanged: controller.setCarrierHz,
                    ),
                    const SizedBox(height: 10),
                    _LabeledSlider(
                      label: 'Beat Frequency',
                      valueText: '${params.beatHz.toStringAsFixed(1)} Hz',
                      subtitle:
                          'L ${params.leftHz.toStringAsFixed(2)} Hz  ·  '
                          'R ${params.rightHz.toStringAsFixed(2)} Hz',
                      value: params.beatHz,
                      min: BinauralParams.minBeatHz,
                      max: BinauralParams.maxBeatHz,
                      divisions: 99,
                      onChanged: controller.setBeatHz,
                    ),
                    const SizedBox(height: 10),
                    _LabeledSlider(
                      label: 'Beat Volume',
                      valueText: '${(params.volume * 100).round()}%',
                      value: params.volume,
                      min: 0.0,
                      max: 1.0,
                      onChanged: controller.setBinauralVolume,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.subtitle,
    this.divisions,
  });

  final String label;
  final String valueText;
  final String? subtitle;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
            const Spacer(),
            Text(
              valueText,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle!,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 11,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
