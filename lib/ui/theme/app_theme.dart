/// Calm, low-glare dark theme and brainwave-band accent color helpers.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/binaural_params.dart';
import '../../domain/mixer_state.dart';

abstract final class AppColors {
  static const Color background = Color(0xFF0B0F19);
  static const Color surface = Color(0xFF131A2A);
  static const Color surfaceElevated = Color(0xFF1A2338);
  static const Color border = Color(0xFF23304A);
  static const Color textPrimary = Color(0xFFEEF2FF);
  static const Color textSecondary = Color(0xFF94A3C4);
  static const Color textMuted = Color(0xFF647494);

  static const Color deltaAccent = Color(0xFF6366F1); // Deep Indigo
  static const Color thetaAccent = Color(0xFF8B5CF6); // Soft Violet
  static const Color alphaAccent = Color(0xFF2DD4BF); // Calm Teal
  static const Color betaAccent = Color(0xFFF59E0B); // Warm Amber
  static const Color gammaAccent = Color(0xFFFB7185); // Soft Coral
  static const Color ambientAccent = Color(0xFF38BDF8); // Coastal Cyan
}

/// Returns the accent color mapped to a specific [BrainwaveBand].
Color accentColorForBand(BrainwaveBand band) {
  switch (band) {
    case BrainwaveBand.delta:
      return AppColors.deltaAccent;
    case BrainwaveBand.theta:
      return AppColors.thetaAccent;
    case BrainwaveBand.alpha:
      return AppColors.alphaAccent;
    case BrainwaveBand.beta:
      return AppColors.betaAccent;
    case BrainwaveBand.gamma:
      return AppColors.gammaAccent;
  }
}

/// Returns the active accent color for the current [MixerState].
Color accentColorForState(MixerState state) {
  if (state.binaural.enabled && state.binaural.volume > 0) {
    return accentColorForBand(state.binaural.band);
  }
  return AppColors.ambientAccent;
}

/// Builds the calm dark Material 3 theme tuned for night and focus sessions.
ThemeData buildAppTheme(Color accent) {
  final colorScheme = ColorScheme.dark(
    primary: accent,
    onPrimary: const Color(0xFF081018),
    secondary: accent.withValues(alpha: 0.8),
    surface: AppColors.surface,
    onSurface: AppColors.textPrimary,
    outline: AppColors.border,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: AppColors.background,
    cardTheme: CardThemeData(
      color: AppColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.border, width: 1),
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: accent,
      inactiveTrackColor: AppColors.border,
      thumbColor: AppColors.textPrimary,
      overlayColor: accent.withValues(alpha: 0.16),
      trackHeight: 4,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: AppColors.surfaceElevated,
      selectedColor: accent.withValues(alpha: 0.22),
      side: const BorderSide(color: AppColors.border),
      labelStyle: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: AppColors.textPrimary,
    ),
    textTheme: const TextTheme(
      headlineMedium: TextStyle(
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
      ),
      titleLarge: TextStyle(
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
      ),
      titleMedium: TextStyle(
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w600,
      ),
      bodyMedium: TextStyle(color: AppColors.textSecondary),
      bodySmall: TextStyle(color: AppColors.textMuted),
    ),
  );
}
