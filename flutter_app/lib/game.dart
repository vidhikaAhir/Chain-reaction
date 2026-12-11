// Live game: turns, elimination, CPU players and the timed playback of chain
// reactions. No Flutter imports, so it can be unit tested and driven by any UI.

import 'dart:isolate';

import 'ai.dart';
import 'board.dart';
import 'player.dart';

export 'board.dart';
export 'player.dart';

/// What a new game is set up with.
class GameConfig {
  const GameConfig({
    this.shape = BoardShape.square,
    this.size = BoardSize.classic,
    this.players = const [Player.red, Player.blue],
    this.cpu = const {},
  });

  final BoardShape shape;
  final BoardSize size;

  /// Seats in turn order (2–4).
  final List<Player> players;

  /// Seats played by the computer.
  final Set<Player> cpu;
}

/// One explosion, for the flash/shockwave effect.
class Burst {
  const Burst(this.cell, this.owner, this.start);
  final int cell;
  final Player owner;
  final double start; // clock seconds
}

/// Chooses a CPU move without blocking the caller.
typedef MoveChooser = Future<int?> Function(
  Board board,
  Player me,
  List<Player> players,
);

Future<int?> _chooseInIsolate(Board board, Player me, List<Player> players) =>
    Isolate.run(() => chooseMove(board, me, players));

final Stopwatch _watch = Stopwatch()..start();
double _monotonicSeconds() => _watch.elapsedMicroseconds / 1e6;
Future<void> _realDelay(Duration d) => Future<void>.delayed(d);

class GameState {
  GameState({
    GameConfig config = const GameConfig(),
    double Function()? clock,
    Future<void> Function(Duration)? delay,
    MoveChooser? chooseMove,
    this.cpuThinkTime = const Duration(milliseconds: 600),
  }) : _config = config,
       board = Board.forShape(config.shape, config.size),
       currentPlayer = config.players.first,
       clock = clock ?? _monotonicSeconds,
       _delay = delay ?? _realDelay,
       _chooseMove = chooseMove ?? _chooseInIsolate {
    _scheduleCpu();
  }

  static const double travelDuration = 0.22;

  /// Seconds on a monotonic clock. All animation timestamps use it; the renderer
  /// reads it too so it can interpolate by time.
  final double Function() clock;
  final Future<void> Function(Duration) _delay;
  final MoveChooser _chooseMove;

  /// Minimum time a CPU turn takes, so its moves can be followed.
  final Duration cpuThinkTime;

  GameConfig _config;
  GameConfig get config => _config;

  Board board;
  int get rows => board.rows;
  int get cols => board.cols;
  int capacity(int r, int c) => board.capacity(board.index(r, c));
  Player? ownerAt(int r, int c) => board.owners[board.index(r, c)];
  int countAt(int r, int c) => board.counts[board.index(r, c)];

  Player currentPlayer;
  Player? winner;
  int moveCount = 0;

  /// Orbs in flight for the current wave; they left at [waveStart].
  List<Shot> travelers = const [];
  double waveStart = double.negativeInfinity;

  /// Recent explosions (pruned once they are a second old).
  final List<Burst> bursts = [];

  /// When each cell last gained an orb (key: cell index), for the spring-in effect.
  final Map<int, double> lastBump = {};

  /// Incremented once per explosion wave (drives haptics).
  int waveCount = 0;

  /// True while a chain reaction is being played out; no moves are accepted meanwhile.
  bool isResolving = false;

  /// Completes when the CPU turn in progress (if any) has been played.
  Future<void> cpuTurn = Future.value();

  /// Bumped by [newGame] so a chain or CPU turn still running knows it is stale.
  int _generation = 0;

  /// Called whenever observable state changes.
  void Function()? onChanged;

  bool get isCpuTurn => !isOver && _config.cpu.contains(currentPlayer);

  /// True once there is a winner, or once every human seat is out: there is no
  /// point making people watch the computers finish the game.
  bool get isOver => winner != null || humansOut;

  /// Every human player has been eliminated (false when only CPUs are playing).
  bool get humansOut {
    final humans = _config.players.where((p) => !_config.cpu.contains(p));
    return humans.isNotEmpty && !humans.any(isAlive);
  }

  /// Everyone has an orb until their first move; after the first round a player
  /// with no orbs left is out. (No chain can happen during the first round.)
  bool isAlive(Player p) =>
      moveCount < _config.players.length || board.orbsOf(p) > 0;

  List<Player> get alivePlayers => _config.players.where(isAlive).toList();

  bool canPlace(int r, int c) {
    if (isOver || isResolving || isCpuTurn) return false;
    if (r < 0 || r >= rows || c < 0 || c >= cols) return false;
    return board.canPlace(board.index(r, c), currentPlayer);
  }

  /// Places an orb for the current (human) player. The returned future completes
  /// when the resulting chain reaction has finished (immediately if rejected).
  Future<void> placeOrb(int r, int c) {
    if (!canPlace(r, c)) return Future.value();
    return _play(board.index(r, c));
  }

  /// Starts over, optionally with a new setup. Anything still in progress is
  /// abandoned and can no longer touch state.
  void newGame([GameConfig? config]) {
    _generation++;
    if (config != null) _config = config;
    board = Board.forShape(_config.shape, _config.size);
    currentPlayer = _config.players.first;
    winner = null;
    moveCount = 0;
    travelers = const [];
    bursts.clear();
    lastBump.clear();
    isResolving = false;
    _notify();
    _scheduleCpu();
  }

  Future<void> _play(int i) {
    board.place(i, currentPlayer);
    lastBump[i] = clock();
    moveCount++;
    isResolving = true;
    _notify();
    return _resolveChain(_generation);
  }

  void _scheduleCpu() {
    if (!isCpuTurn) return;
    final generation = _generation;
    final me = currentPlayer;
    cpuTurn = () async {
      final (move, _) = await (
        _chooseMove(board.copy(), me, alivePlayers),
        _delay(cpuThinkTime),
      ).wait;
      if (generation != _generation || move == null) return;
      await _play(move);
    }();
  }

  /// Plays the chain out on the live board, one wave at a time, and stops early
  /// once the game is over.
  Future<void> _resolveChain(int generation) async {
    while (!_checkGameOver()) {
      final now = clock();
      final shots = board.explodeWave();
      if (shots.isEmpty) break;

      bursts.removeWhere((b) => now - b.start > 1);
      final exploded = <int>{};
      for (final s in shots) {
        if (exploded.add(s.from)) bursts.add(Burst(s.from, s.owner, now));
      }
      travelers = shots;
      waveStart = now;
      waveCount++;
      _notify();

      await _delay(Duration(microseconds: (travelDuration * 1e6).round()));
      // newGame() already owns the state; leave it untouched.
      if (generation != _generation) return;

      board.land(travelers);
      final landed = clock();
      for (final s in travelers) {
        lastBump[s.to] = landed;
      }
      travelers = const [];
      _notify();
    }

    isResolving = false;
    if (!isOver) currentPlayer = _nextAlive();
    _notify();
    _scheduleCpu();
  }

  Player _nextAlive() {
    final players = _config.players;
    final from = players.indexOf(currentPlayer);
    for (var k = 1; k <= players.length; k++) {
      final p = players[(from + k) % players.length];
      if (isAlive(p)) return p;
    }
    return currentPlayer;
  }

  /// Sets [winner] once only one player is left. Returns true when the game is over.
  bool _checkGameOver() {
    if (moveCount < _config.players.length) return false;
    final alive = alivePlayers;
    if (alive.length == 1) winner = alive.single;
    return isOver;
  }

  void _notify() => onChanged?.call();
}
