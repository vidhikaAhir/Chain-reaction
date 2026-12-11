import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'board_geometry.dart';
import 'game.dart';
import 'palette.dart';

/// Draws every orb, orb in flight and explosion in one pass, interpolating by time.
/// Repaints whenever [repaint] ticks (once per frame).
class BoardPainter extends CustomPainter {
  BoardPainter({
    required this.game,
    required this.geometry,
    required this.reduceMotion,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final GameState game;
  final BoardGeometry geometry;
  final bool reduceMotion;

  double get cellSize => geometry.cellSize;
  double get orbRadius => cellSize * 0.15;

  Offset center(int i) => geometry.center(i);

  @override
  void paint(Canvas canvas, Size size) {
    if (cellSize <= 0) return;
    final now = game.clock();
    _drawBursts(canvas, now);
    _drawOrbs(canvas, now);
    _drawTravelers(canvas, now);
  }

  // Resting orbs: clusters slowly orbit; cells one orb from exploding spin faster and shake.
  void _drawOrbs(Canvas canvas, double t) {
    final board = game.board;
    for (var i = 0; i < board.length; i++) {
      final owner = board.owners[i];
      final count = board.counts[i];
      if (owner == null || count <= 0) continue;
      final critical = count >= board.capacity(i) - 1;
      final seed = (board.rowOf(i) * 31 + board.colOf(i) * 17).toDouble();
      var p = center(i);
      var angle = seed;
      if (!reduceMotion) {
        angle += t * (critical ? 2.8 : 0.7);
        if (critical) {
          p +=
              Offset(math.sin(t * 47 + seed), math.cos(t * 53 + seed)) *
              (cellSize * 0.025);
        }
      }
      final scale = _popScale(game.lastBump[i], t);
      final n = math.min(count, 6);
      final spread =
          orbRadius *
          switch (n) {
            1 => 0.0,
            2 => 0.95,
            <= 4 => 1.15,
            _ => 1.4,
          };
      for (var k = 0; k < n; k++) {
        final a = angle + k * 2 * math.pi / n;
        final q = p + Offset(math.cos(a), math.sin(a)) * (spread * scale);
        _drawSphere(canvas, q, orbRadius * scale, owner);
      }
    }
  }

  // Orbs flying to neighbours, with a blurred glow and a short trail.
  void _drawTravelers(Canvas canvas, double now) {
    final travelers = game.travelers;
    if (travelers.isEmpty) return;
    final raw = ((now - game.waveStart) / GameState.travelDuration).clamp(
      0.0,
      1.0,
    );
    final progress = raw < 0.5
        ? 2 * raw * raw
        : 1 - math.pow(-2 * raw + 2, 2) / 2; // ease in-out

    Offset position(Shot t, double k) =>
        Offset.lerp(center(t.from), center(t.to), k)!;

    final glow = Paint()
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, cellSize * 0.09);
    for (final t in travelers) {
      glow.color = t.owner.color.withValues(alpha: 0.75);
      canvas.drawCircle(position(t, progress), orbRadius * 1.7, glow);
    }
    for (final t in travelers) {
      for (var k = 1; k <= 3; k++) {
        final behind = math.max(0.0, progress - k * 0.08);
        _drawSphere(
          canvas,
          position(t, behind),
          orbRadius * (1 - 0.18 * k),
          t.owner,
          opacity: 0.4 - 0.1 * k,
        );
      }
      _drawSphere(canvas, position(t, progress), orbRadius * 0.95, t.owner);
    }
  }

  // Exploding cells: a bright flash and an expanding shockwave ring.
  void _drawBursts(Canvas canvas, double now) {
    const life = 0.45;
    for (final b in game.bursts) {
      final age = now - b.start;
      if (age < 0 || age >= life) continue;
      final k = age / life;
      final p = center(b.cell);

      final flashR = cellSize * 0.55;
      canvas.drawCircle(
        p,
        flashR,
        Paint()
          ..shader = ui.Gradient.radial(p, flashR, [
            b.owner.highlight.withValues(alpha: 0.8 * (1 - k) * (1 - k)),
            b.owner.highlight.withValues(alpha: 0),
          ]),
      );

      canvas.drawCircle(
        p,
        cellSize * (0.2 + 0.8 * k),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.5 + 3 * (1 - k)
          ..color = b.owner.color.withValues(alpha: 0.9 * (1 - k)),
      );
    }
  }

  /// Springy scale for an orb that just arrived: grows from 0.4 and settles at 1.
  double _popScale(double? bump, double now) {
    if (bump == null || reduceMotion) return 1;
    final a = now - bump;
    if (a < 0 || a >= 0.5) return 1;
    return 1 - 0.6 * math.exp(-a * 9) * math.cos(a * 22);
  }

  /// A shaded sphere: contact shadow, lit-from-top-left gradient and a specular highlight.
  void _drawSphere(
    Canvas canvas,
    Offset p,
    double r,
    Player owner, {
    double opacity = 1,
  }) {
    if (r <= 0 || opacity <= 0) return;
    final rect = Rect.fromCircle(center: p, radius: r);
    canvas.drawOval(
      rect.shift(Offset(0, r * 0.28)).deflate(r * 0.12),
      Paint()..color = Colors.black.withValues(alpha: 0.35 * opacity),
    );
    canvas.drawOval(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          p.translate(-r * 0.35, -r * 0.4),
          r * 1.7,
          [
            owner.highlight.withValues(alpha: opacity),
            owner.color.withValues(alpha: opacity),
            owner.deep.withValues(alpha: opacity),
          ],
          const [0, 0.5, 1],
        ),
    );
    canvas.drawOval(
      Rect.fromLTWH(p.dx - r * 0.55, p.dy - r * 0.62, r * 0.42, r * 0.3),
      Paint()..color = Colors.white.withValues(alpha: 0.7 * opacity),
    );
  }

  @override
  bool shouldRepaint(BoardPainter old) =>
      old.game != game ||
      old.geometry != geometry ||
      old.reduceMotion != reduceMotion;
}
