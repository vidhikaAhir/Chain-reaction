import 'dart:math' as math;
import 'dart:ui';

import 'board.dart';

/// Where each cell sits on screen, shared by the tiles and the orb painter.
///
/// [cellSize] is the tile width. Square tiles are square; hex tiles are pointy-top
/// hexagons, 2/√3 times taller than wide, with odd rows shifted half a step right.
class BoardGeometry {
  BoardGeometry._(this.board, this.cellSize, this.spacing);

  /// The largest cells that fit [available].
  factory BoardGeometry.fit(Board board, Size available, double spacing) {
    final rows = board.rows, cols = board.cols;
    final double fitWidth, fitHeight;
    switch (board.shape) {
      case BoardShape.square:
        fitWidth = (available.width - spacing * (cols - 1)) / cols;
        fitHeight = (available.height - spacing * (rows - 1)) / rows;
      case BoardShape.hex:
        fitWidth = (available.width - spacing * (cols - 0.5)) / (cols + 0.5);
        fitHeight =
            (available.height - _rowGapFactor * spacing * (rows - 1)) /
            (_hexAspect * (0.75 * (rows - 1) + 1));
    }
    final size = math.max(0.0, math.min(fitWidth, fitHeight).floorToDouble());
    return BoardGeometry._(board, size, spacing);
  }

  static final double _hexAspect = 2 / math.sqrt(3); // height / width
  static final double _rowGapFactor = math.sqrt(3) / 2;

  final Board board;
  final double cellSize;
  final double spacing;

  bool get isHex => board.shape == BoardShape.hex;

  Size get tileSize => Size(cellSize, isHex ? cellSize * _hexAspect : cellSize);

  double get _colStep => cellSize + spacing;
  double get _rowStep => isHex
      ? 0.75 * tileSize.height + _rowGapFactor * spacing
      : cellSize + spacing;

  /// Total size of the laid-out board.
  Size get size {
    final width =
        board.cols * _colStep -
        spacing +
        (isHex && board.rows > 1 ? _colStep / 2 : 0);
    final height = (board.rows - 1) * _rowStep + tileSize.height;
    return Size(width, height);
  }

  Offset center(int i) {
    final r = board.rowOf(i), c = board.colOf(i);
    final shift = isHex && r.isOdd ? _colStep / 2 : 0.0;
    return Offset(
      c * _colStep + shift + cellSize / 2,
      r * _rowStep + tileSize.height / 2,
    );
  }

  Rect tileRect(int i) => Rect.fromCenter(
    center: center(i),
    width: tileSize.width,
    height: tileSize.height,
  );

  @override
  bool operator ==(Object other) =>
      other is BoardGeometry &&
      identical(other.board, board) &&
      other.cellSize == cellSize &&
      other.spacing == spacing;

  @override
  int get hashCode => Object.hash(identityHashCode(board), cellSize, spacing);
}
