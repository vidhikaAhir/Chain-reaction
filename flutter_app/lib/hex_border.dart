import 'package:flutter/material.dart';

/// A pointy-top hexagon filling its rect, for hex-board tiles.
class HexBorder extends OutlinedBorder {
  const HexBorder({super.side});

  static Path _path(Rect r) {
    final w = r.width, h = r.height;
    return Path()
      ..moveTo(r.left + w / 2, r.top)
      ..lineTo(r.right, r.top + h / 4)
      ..lineTo(r.right, r.top + 3 * h / 4)
      ..lineTo(r.left + w / 2, r.bottom)
      ..lineTo(r.left, r.top + 3 * h / 4)
      ..lineTo(r.left, r.top + h / 4)
      ..close();
  }

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.width);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      _path(rect.deflate(side.width));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    canvas.drawPath(
      _path(rect.deflate(side.width / 2)),
      side.toPaint()..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  HexBorder copyWith({BorderSide? side}) => HexBorder(side: side ?? this.side);

  @override
  ShapeBorder scale(double t) => HexBorder(side: side.scale(t));

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is HexBorder
      ? HexBorder(side: BorderSide.lerp(a.side, side, t))
      : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is HexBorder
      ? HexBorder(side: BorderSide.lerp(side, b.side, t))
      : super.lerpTo(b, t);
}
