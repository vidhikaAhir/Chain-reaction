import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Confetti over the whole screen with a pulsing "`Name` wins!" banner (or just
/// the banner, for a game-over message).
class CelebrationOverlay extends StatefulWidget {
  const CelebrationOverlay({
    super.key,
    required this.color,
    required this.accent,
    required this.message,
    required this.clock,
    required this.frames,
    required this.onTap,
    this.confetti = true,
  });

  final Color color;
  final Color accent;
  final String message;
  final double Function() clock;
  final Listenable frames;
  final VoidCallback onTap;

  /// False for a game-over banner without the party.
  final bool confetti;

  @override
  State<CelebrationOverlay> createState() => _CelebrationOverlayState();
}

class _CelebrationOverlayState extends State<CelebrationOverlay> {
  late final double _shownAt = widget.clock();
  final int _seed = math.Random().nextInt(1 << 32);

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: Semantics(
        button: true,
        label: '${widget.message} Tap to play again',
        excludeSemantics: true,
        onTap: widget.onTap,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (widget.confetti)
              CustomPaint(
                painter: _ConfettiPainter(
                  color: widget.color,
                  accent: widget.accent,
                  seed: _seed,
                  clock: widget.clock,
                  repaint: widget.frames,
                ),
              ),
            Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListenableBuilder(
                      listenable: widget.frames,
                      builder: (context, child) => Transform.scale(
                        scale:
                            1 +
                            0.05 * math.sin((widget.clock() - _shownAt) * 3.5),
                        child: child,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color.lerp(
                                widget.color,
                                Colors.white,
                                0.12,
                              )!.withValues(alpha: 0.9),
                              widget.color.withValues(alpha: 0.9),
                            ],
                          ),
                          boxShadow: const [
                            BoxShadow(color: Colors.black38, blurRadius: 12),
                          ],
                        ),
                        child: Text(
                          widget.message,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Tap anywhere to play again',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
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

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter({
    required this.color,
    required this.accent,
    required this.seed,
    required this.clock,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final Color color;
  final Color accent;
  final int seed;
  final double Function() clock;

  @override
  void paint(Canvas canvas, Size size) {
    const count = 120;
    final t = clock();
    final rng = math.Random(seed); // same pieces every frame
    final piece = Paint()..color = color.withValues(alpha: 0.9);
    final sprinkle = Paint()..color = accent.withValues(alpha: 0.85);

    for (var i = 0; i < count; i++) {
      final x = i / count * size.width;
      final speed = 60.0 + 140.0 * rng.nextDouble(); // points/sec
      final drift = (rng.nextDouble() - 0.5) * 40.0;
      final phase = rng.nextDouble() * math.pi * 2;
      final y = (t * speed + i * 10.0) % (size.height + 60.0) - 60.0;
      final w = 6.0 + 6.0 * rng.nextDouble();
      final h = 10.0 + 10.0 * rng.nextDouble();

      canvas.save();
      canvas.translate(x + drift, y);
      canvas.rotate(math.sin(t * 3 + phase) * 0.8);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: w, height: h),
          const Radius.circular(2),
        ),
        piece,
      );
      if (i % 3 == 0) canvas.drawCircle(Offset.zero, w / 3, sprinkle);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) =>
      old.color != color || old.accent != accent || old.seed != seed;
}
