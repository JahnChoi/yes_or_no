import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// A one-shot shower of confetti that falls across the whole area it covers,
/// then fades out and paints nothing. It never takes taps, so the screen
/// underneath stays usable while it plays.
class ConfettiRain extends StatefulWidget {
  const ConfettiRain({
    super.key,
    this.duration = const Duration(seconds: 6),
    this.pieces = 160,
    this.seed,
  });

  /// How long the shower lasts, fade-out included.
  final Duration duration;
  final int pieces;

  /// Fixes the random layout (for tests).
  final int? seed;

  @override
  State<ConfettiRain> createState() => _ConfettiRainState();
}

class _ConfettiRainState extends State<ConfettiRain> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: widget.duration)..forward();
  late final List<_Piece> _pieces = _Piece.scatter(widget.pieces, math.Random(widget.seed));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => _controller.isCompleted
              ? const SizedBox.expand()
              : CustomPaint(
                  size: Size.infinite,
                  painter: _ConfettiPainter(
                    pieces: _pieces,
                    seconds: _controller.value * widget.duration.inMilliseconds / 1000,
                    totalSeconds: widget.duration.inMilliseconds / 1000,
                  ),
                ),
        ),
      ),
    );
  }
}

const _colors = [
  AppColors.yes,
  AppColors.no,
  AppColors.admin,
  Color(0xFF5B8DEF),
  Color(0xFFB57BFF),
  Color(0xFFF4F4F6),
];

class _Piece {
  _Piece({
    required this.x,
    required this.delay,
    required this.fallTime,
    required this.sway,
    required this.swaySpeed,
    required this.phase,
    required this.spin,
    required this.flip,
    required this.size,
    required this.color,
    required this.round,
  });

  /// Horizontal start, 0..1 of the width.
  final double x;

  /// Seconds before this piece starts falling.
  final double delay;

  /// Seconds to fall from above the top edge to below the bottom.
  final double fallTime;

  /// Side-to-side drift in logical pixels, and how fast it swings.
  final double sway;
  final double swaySpeed;
  final double phase;

  /// Radians per second of spin, and of the "flutter" that squashes it.
  final double spin;
  final double flip;
  final double size;
  final Color color;

  /// Round dot instead of a paper strip.
  final bool round;

  static List<_Piece> scatter(int count, math.Random r) => [
        for (var i = 0; i < count; i++)
          _Piece(
            x: r.nextDouble(),
            delay: r.nextDouble() * 2.2,
            fallTime: 2.4 + r.nextDouble() * 1.8,
            sway: 10 + r.nextDouble() * 30,
            swaySpeed: 1.5 + r.nextDouble() * 2.5,
            phase: r.nextDouble() * math.pi * 2,
            spin: (r.nextDouble() - 0.5) * 10,
            flip: 3 + r.nextDouble() * 6,
            size: 6 + r.nextDouble() * 6,
            color: _colors[r.nextInt(_colors.length)],
            round: r.nextDouble() < 0.25,
          ),
      ];
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter({required this.pieces, required this.seconds, required this.totalSeconds});

  final List<_Piece> pieces;
  final double seconds;
  final double totalSeconds;

  @override
  void paint(Canvas canvas, Size size) {
    // Everything fades out over the last second.
    final fade = ((totalSeconds - seconds) / 1.0).clamp(0.0, 1.0);
    final paint = Paint();
    for (final p in pieces) {
      final t = seconds - p.delay;
      if (t < 0) continue;
      final progress = t / p.fallTime;
      if (progress > 1) continue;
      final y = -20 + progress * (size.height + 40);
      final x = p.x * size.width + math.sin(t * p.swaySpeed + p.phase) * p.sway;
      paint.color = p.color.withValues(alpha: fade);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p.phase + t * p.spin);
      if (p.round) {
        canvas.drawCircle(Offset.zero, p.size * 0.4, paint);
      } else {
        // Squash one axis to fake a strip tumbling in 3D.
        final squash = math.cos(t * p.flip + p.phase).abs() * 0.85 + 0.15;
        canvas.drawRect(
          Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size * 0.45 * squash),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.seconds != seconds;
}
