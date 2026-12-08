/// Subtle breathing halo animation indicating active audio playback.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Calm, low-glare pulsing orb surrounding the primary Play/Pause button.
class PlayingPulseOrb extends StatefulWidget {
  const PlayingPulseOrb({
    super.key,
    required this.isPlaying,
    required this.accentColor,
    required this.onPressed,
    this.size = 240,
  });

  final bool isPlaying;
  final Color accentColor;
  final VoidCallback onPressed;
  final double size;

  @override
  State<PlayingPulseOrb> createState() => _PlayingPulseOrbState();
}

class _PlayingPulseOrbState extends State<PlayingPulseOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5200),
    );
    if (widget.isPlaying) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant PlayingPulseOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.isPlaying && _controller.isAnimating) {
      _controller.animateTo(
        0.0,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final phase = _controller.value * 2 * math.pi;
          // Gentle breathing factor in [0.0, 1.0].
          final breath = widget.isPlaying ? (0.5 - 0.5 * math.cos(phase)) : 0.0;
          final secondWave = widget.isPlaying
              ? (0.5 - 0.5 * math.cos(phase - math.pi * 0.65))
              : 0.0;

          return CustomPaint(
            painter: _BreathingHaloPainter(
              accentColor: widget.accentColor,
              breath: breath,
              secondWave: secondWave,
              isPlaying: widget.isPlaying,
            ),
            child: Center(child: child),
          );
        },
        child: Semantics(
          button: true,
          label: widget.isPlaying ? 'Pause audio' : 'Play audio',
          child: Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: widget.onPressed,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.isPlaying
                      ? widget.accentColor.withValues(alpha: 0.16)
                      : AppColors.surfaceElevated,
                  border: Border.all(
                    color: widget.isPlaying
                        ? widget.accentColor.withValues(alpha: 0.65)
                        : AppColors.border,
                    width: 1.5,
                  ),
                  boxShadow: widget.isPlaying
                      ? [
                          BoxShadow(
                            color: widget.accentColor.withValues(alpha: 0.22),
                            blurRadius: 32,
                            spreadRadius: 2,
                          ),
                        ]
                      : const [],
                ),
                child: Icon(
                  widget.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 44,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BreathingHaloPainter extends CustomPainter {
  _BreathingHaloPainter({
    required this.accentColor,
    required this.breath,
    required this.secondWave,
    required this.isPlaying,
  });

  final Color accentColor;
  final double breath;
  final double secondWave;
  final bool isPlaying;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final maxRadius = size.shortestSide * 0.48;

    // Soft ambient radial glow behind the play button.
    final glowRadius = maxRadius * (0.64 + 0.24 * breath);
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          accentColor.withValues(
            alpha: isPlaying ? 0.22 + 0.08 * breath : 0.06,
          ),
          accentColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: glowRadius));
    canvas.drawCircle(center, glowRadius, glowPaint);

    // Inner breathing ring.
    final ring1Radius = maxRadius * (0.56 + 0.16 * breath);
    final ring1Paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = accentColor.withValues(
        alpha: isPlaying ? 0.34 * (1.0 - 0.45 * breath) : 0.14,
      );
    canvas.drawCircle(center, ring1Radius, ring1Paint);

    // Outer subtle echo ring when actively playing.
    if (isPlaying) {
      final ring2Radius = maxRadius * (0.70 + 0.24 * secondWave);
      final ring2Paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = accentColor.withValues(
          alpha: 0.20 * (1.0 - 0.65 * secondWave),
        );
      canvas.drawCircle(center, ring2Radius, ring2Paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BreathingHaloPainter oldDelegate) {
    return oldDelegate.breath != breath ||
        oldDelegate.secondWave != secondWave ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.accentColor != accentColor;
  }
}
