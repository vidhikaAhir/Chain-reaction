// Board state and the chain-reaction rules. Pure Dart (no Flutter), shared by the
// live game (which animates each wave) and the AI (which resolves chains instantly).

import 'player.dart';

enum BoardShape { square, hex }

/// How big the board is. Every size is taller than wide, with similar cell
/// counts for both shapes.
enum BoardSize {
  small,
  classic,
  large;

  /// (rows, cols) for [shape].
  (int, int) dimensions(BoardShape shape) => switch ((this, shape)) {
    (small, BoardShape.square) => (8, 6),
    (small, BoardShape.hex) => (9, 6),
    (classic, BoardShape.square) => (10, 8),
    (classic, BoardShape.hex) => (11, 7),
    (large, BoardShape.square) => (12, 10),
    (large, BoardShape.hex) => (13, 8),
  };
}

/// One orb sent by an exploding cell to a neighbour (cell indices).
class Shot {
  const Shot(this.from, this.to, this.owner);
  final int from, to;
  final Player owner;
}

class Board {
  Board(this.shape, this.rows, this.cols)
    : owners = List<Player?>.filled(rows * cols, null),
      counts = List<int>.filled(rows * cols, 0),
      neighbors = _buildNeighbors(shape, rows, cols);

  Board._copy(Board other)
    : shape = other.shape,
      rows = other.rows,
      cols = other.cols,
      owners = List.of(other.owners),
      counts = List.of(other.counts),
      neighbors = other.neighbors;

  /// An empty board of [shape] and [size].
  factory Board.forShape(
    BoardShape shape, [
    BoardSize size = BoardSize.classic,
  ]) {
    final (rows, cols) = size.dimensions(shape);
    return Board(shape, rows, cols);
  }

  final BoardShape shape;
  final int rows, cols;

  /// Per cell (index = row * cols + col).
  final List<Player?> owners;
  final List<int> counts;

  /// Neighbour cell indices of each cell. A cell's capacity is its neighbour count.
  final List<List<int>> neighbors;

  int get length => owners.length;
  int index(int r, int c) => r * cols + c;
  int rowOf(int i) => i ~/ cols;
  int colOf(int i) => i % cols;
  int capacity(int i) => neighbors[i].length;
  int get maxCapacity => shape == BoardShape.square ? 4 : 6;

  Board copy() => Board._copy(this);

  bool canPlace(int i, Player p) => owners[i] == null || owners[i] == p;

  void place(int i, Player p) {
    owners[i] = p;
    counts[i]++;
  }

  /// Explodes every cell at or above capacity at once: each loses exactly its
  /// capacity (keeping any surplus) and sends one orb to each neighbour.
  /// Returns the orbs sent; empty when nothing was ready to explode.
  List<Shot> explodeWave() {
    final shots = <Shot>[];
    for (var i = 0; i < length; i++) {
      final owner = owners[i];
      final cap = capacity(i);
      if (owner == null || counts[i] < cap) continue;
      counts[i] -= cap;
      if (counts[i] == 0) owners[i] = null;
      for (final n in neighbors[i]) {
        shots.add(Shot(i, n, owner));
      }
    }
    return shots;
  }

  /// Delivers orbs sent by [explodeWave]; each target is captured by the sender.
  void land(List<Shot> shots) {
    for (final s in shots) {
      owners[s.to] = s.owner;
      counts[s.to]++;
    }
  }

  int orbsOf(Player p) {
    var n = 0;
    for (var i = 0; i < length; i++) {
      if (owners[i] == p) n += counts[i];
    }
    return n;
  }

  /// The only player with orbs on the board, or null if there are none or several.
  Player? soleOwner() {
    Player? only;
    for (final o in owners) {
      if (o == null || o == only) continue;
      if (only != null) return null;
      only = o;
    }
    return only;
  }

  /// Plays a chain reaction out instantly. Stops once one player owns every orb
  /// (chains can only happen after everyone has moved, so that means a win).
  void resolve() {
    for (var wave = 0; wave < 10000; wave++) {
      if (soleOwner() != null) return;
      final shots = explodeWave();
      if (shots.isEmpty) return;
      land(shots);
    }
  }

  static List<List<int>> _buildNeighbors(BoardShape shape, int rows, int cols) {
    return [
      for (var r = 0; r < rows; r++)
        for (var c = 0; c < cols; c++)
          [
            for (final (dr, dc) in _offsets(shape, r))
              if (r + dr >= 0 && r + dr < rows && c + dc >= 0 && c + dc < cols)
                (r + dr) * cols + (c + dc),
          ],
    ];
  }

  // Hex boards use "odd-r" offset rows: pointy-top hexagons, odd rows shifted half a cell right.
  static List<(int, int)> _offsets(BoardShape shape, int r) => switch (shape) {
    BoardShape.square => const [(-1, 0), (1, 0), (0, -1), (0, 1)],
    BoardShape.hex when r.isEven => const [
      (-1, -1), (-1, 0), (0, -1), (0, 1), (1, -1), (1, 0), //
    ],
    BoardShape.hex => const [
      (-1, 0), (-1, 1), (0, -1), (0, 1), (1, 0), (1, 1), //
    ],
  };
}
