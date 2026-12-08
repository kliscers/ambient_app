/// Session / sleep timer selector card with gentle fade-out support.
library;

import 'package:material_ui/material_ui.dart';

import '../../state/mixer_controller.dart';
import '../theme/app_theme.dart';

class SleepTimerBar extends StatelessWidget {
  const SleepTimerBar({super.key, required this.controller});

  static const List<int?> _presetMinutes = [null, 15, 30, 45, 60];

  final MixerController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final selectedMinutes = state.timerDuration?.inMinutes;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.bedtime_outlined,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Sleep Timer',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const SizedBox(width: 8),
                if (state.remainingTime != null)
                  Text(
                    '${_formatRemaining(state.remainingTime!)} left',
                    style: TextStyle(
                      color: accentColorForState(state),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  )
                else
                  const Text(
                    'Continuous',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final minutes in _presetMinutes)
                  ChoiceChip(
                    label: Text(minutes == null ? 'Off' : '${minutes}m'),
                    selected: selectedMinutes == minutes,
                    onSelected: (_) => controller.setSleepTimer(
                      minutes == null ? null : Duration(minutes: minutes),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _formatRemaining(Duration duration) {
    final total = duration.inSeconds.clamp(0, 86400);
    final m = total ~/ 60;
    final s = total % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
}
