/// Presets selector card with built-in brainwave/ambient presets and custom saves.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/preset.dart';
import '../../state/mixer_controller.dart';
import '../theme/app_theme.dart';

class PresetsCard extends StatelessWidget {
  const PresetsCard({super.key, required this.controller});

  final MixerController controller;

  @override
  Widget build(BuildContext context) {
    final activeId = controller.state.activePresetId;
    final brainwavePresets = controller.builtInPresets
        .where((p) => !p.isPureAmbient)
        .toList(growable: false);
    final ambientPresets = controller.builtInPresets
        .where((p) => p.isPureAmbient)
        .toList(growable: false);
    final customPresets = controller.customPresets;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.auto_awesome_outlined,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 10),
                Text('Presets', style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                TextButton.icon(
                  onPressed: () => _showSavePresetDialog(context),
                  icon: const Icon(Icons.bookmark_add_outlined, size: 16),
                  label: const Text('Save Mix'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const _PresetGroupLabel('BRAINWAVE + AMBIENT'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in brainwavePresets)
                  _PresetChip(
                    preset: preset,
                    selected: preset.id == activeId,
                    accent: accentColorForBand(preset.binaural.band),
                    onTap: () => controller.applyPreset(preset),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            const _PresetGroupLabel('PURE AMBIENT'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in ambientPresets)
                  _PresetChip(
                    preset: preset,
                    selected: preset.id == activeId,
                    accent: AppColors.ambientAccent,
                    onTap: () => controller.applyPreset(preset),
                  ),
              ],
            ),
            if (customPresets.isNotEmpty) ...[
              const SizedBox(height: 16),
              const _PresetGroupLabel('SAVED CUSTOM MIXES'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in customPresets)
                    _PresetChip(
                      preset: preset,
                      selected: preset.id == activeId,
                      accent: preset.binaural.enabled
                          ? accentColorForBand(preset.binaural.band)
                          : AppColors.ambientAccent,
                      onTap: () => controller.applyPreset(preset),
                      onDelete: () => controller.deleteCustomPreset(preset.id),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showSavePresetDialog(BuildContext context) async {
    final nameController = TextEditingController();
    final descController = TextEditingController();

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: AppColors.surface,
          title: const Text('Save Custom Mix'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                autofocus: true,
                maxLength: 28,
                decoration: const InputDecoration(
                  labelText: 'Preset Name',
                  hintText: 'e.g., Late Night Reading',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: descController,
                maxLength: 100,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  hintText: 'Short description',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );

    if (saved == true) {
      await controller.saveCurrentAsPreset(
        name: nameController.text,
        description: descController.text,
      );
    }
    nameController.dispose();
    descController.dispose();
  }
}

class _PresetGroupLabel extends StatelessWidget {
  const _PresetGroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: AppColors.textMuted,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.0,
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.preset,
    required this.selected,
    required this.accent,
    required this.onTap,
    this.onDelete,
  });

  final AppPreset preset;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final badge = preset.isPureAmbient
        ? 'Ambient'
        : '${preset.binaural.beatHz.toStringAsFixed(1)} Hz ${preset.binaural.band.label}';

    return Tooltip(
      message: preset.description.isNotEmpty ? preset.description : preset.name,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.18)
                : AppColors.surfaceElevated,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? accent : AppColors.border,
              width: selected ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    preset.name,
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    badge,
                    style: TextStyle(
                      color: selected ? accent : AppColors.textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              if (onDelete != null) ...[
                const SizedBox(width: 8),
                InkWell(
                  onTap: onDelete,
                  borderRadius: BorderRadius.circular(12),
                  child: const Padding(
                    padding: EdgeInsets.all(2),
                    child: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
