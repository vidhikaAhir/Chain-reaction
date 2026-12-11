import 'dart:async';

import 'package:chain_reaction/ai.dart';
import 'package:chain_reaction/game.dart';
import 'package:flutter_test/flutter_test.dart';

GameState instantGame([GameConfig config = const GameConfig()]) => GameState(
  config: config,
  clock: () => 0,
  delay: (_) async {},
  chooseMove: (b, me, ps) async => chooseMove(b, me, ps),
);

void put(GameState g, int r, int c, Player p, int count) {
  final i = g.board.index(r, c);
  g.board.owners[i] = p;
  g.board.counts[i] = count;
}

int burstsAt(GameState g, int r, int c) =>
    g.bursts.where((b) => b.cell == g.board.index(r, c)).length;

/// Red cluster in the top-left corner that, after red places at (0,0), re-explodes
/// (0,0) in wave 3 and overloads (1,1) to 5 orbs. A blue orb far away keeps the game going.
GameState cascadeGame() {
  final g = instantGame();
  put(g, 0, 0, Player.red, 1);
  put(g, 0, 1, Player.red, 2);
  put(g, 1, 0, Player.red, 2);
  put(g, 1, 1, Player.red, 3);
  put(g, 9, 7, Player.blue, 1);
  g.moveCount = 2;
  return g;
}

void main() {
  test('capacity is the number of orthogonal neighbours', () {
    final g = instantGame();
    expect(g.capacity(0, 0), 2);
    expect(g.capacity(0, 3), 3);
    expect(g.capacity(4, 3), 4);
    expect(g.capacity(9, 7), 2);
  });

  test('cannot place on an opponent cell', () async {
    final g = instantGame();
    await g.placeOrb(0, 0); // red
    expect(g.canPlace(0, 0), isFalse); // blue to move
    await g.placeOrb(0, 0);
    expect(g.countAt(0, 0), 1);
    expect(g.currentPlayer, Player.blue);
  });

  test(
    'corner explosion spreads to both neighbours and passes the turn',
    () async {
      final g = instantGame();
      await g.placeOrb(0, 0); // red
      await g.placeOrb(9, 7); // blue
      await g.placeOrb(0, 0); // red: 2 >= capacity 2

      expect(g.countAt(0, 0), 0);
      expect(g.ownerAt(0, 0), isNull);
      for (final (r, c) in [(0, 1), (1, 0)]) {
        expect(g.ownerAt(r, c), Player.red);
        expect(g.countAt(r, c), 1);
      }
      expect(g.waveCount, 1);
      expect(g.winner, isNull);
      expect(g.isResolving, isFalse);
      expect(g.currentPlayer, Player.blue);
    },
  );

  test('a cell can explode more than once in one chain', () async {
    final g = cascadeGame();
    await g.placeOrb(0, 0);
    expect(burstsAt(g, 0, 0), 2);
    expect(g.waveCount, 3);
    expect(g.ownerAt(0, 0), isNull);
  });

  test('an exploding cell keeps its surplus orbs', () async {
    final g = cascadeGame();
    await g.placeOrb(0, 0);
    // (1,1) held 5 when it exploded with capacity 4.
    expect(burstsAt(g, 1, 1), 1);
    expect(g.ownerAt(1, 1), Player.red);
    expect(g.countAt(1, 1), 1);
    // Orbs are conserved: 9 red orbs in, 9 out.
    expect(g.board.orbsOf(Player.red), 9);
  });

  test('chain stops as soon as a player is eliminated', () async {
    final g = instantGame();
    await g.placeOrb(0, 0); // red
    await g.placeOrb(0, 1); // blue
    await g.placeOrb(5, 5); // red
    await g.placeOrb(0, 1); // blue: 2 of 3
    await g.placeOrb(
      0,
      0,
    ); // red: explodes, captures (0,1) -> 3, blue has nothing left

    expect(g.winner, Player.red);
    expect(g.waveCount, 1);
    // (0,1) is at capacity but must not explode once the game is over.
    expect(g.ownerAt(0, 1), Player.red);
    expect(g.countAt(0, 1), 3);
    expect(g.isResolving, isFalse);
    expect(g.currentPlayer, Player.red);
    expect(g.canPlace(9, 7), isFalse);
  });

  test('no winner is declared before moveCount reaches 2', () async {
    final g = instantGame();
    await g.placeOrb(0, 0);
    expect(g.winner, isNull);
  });

  test('new game during a chain cancels it', () async {
    final pending = <Completer<void>>[];
    final g = GameState(
      clock: () => 0,
      delay: (_) {
        final c = Completer<void>();
        pending.add(c);
        return c.future;
      },
    );
    await g.placeOrb(0, 0); // red
    await g.placeOrb(9, 7); // blue
    final chain = g.placeOrb(0, 0); // red: explodes, now waiting mid-wave
    expect(g.isResolving, isTrue);
    expect(g.canPlace(5, 5), isFalse);
    expect(g.travelers, hasLength(2));

    g.newGame();
    expect(g.isResolving, isFalse);
    expect(g.travelers, isEmpty);

    // Let the stale wave "land": it must not touch the fresh game.
    pending.single.complete();
    await chain;

    expect(g.board.owners, everyElement(isNull));
    expect(g.board.counts, everyElement(0));
    expect(g.currentPlayer, Player.red);
    expect(g.moveCount, 0);
    expect(g.isResolving, isFalse);
    expect(g.canPlace(0, 0), isTrue);
  });

  group('hex board', () {
    test('cells have up to 6 neighbours on offset rows', () {
      final b = Board.forShape(BoardShape.hex); // 11 x 7
      expect(b.capacity(b.index(0, 0)), 2); // even-row corner
      expect(b.capacity(b.index(0, 6)), 3);
      expect(b.capacity(b.index(1, 0)), 5); // odd row is shifted right
      expect(b.capacity(b.index(1, 6)), 3);
      expect(b.capacity(b.index(5, 3)), 6);
      final even = b.neighbors[b.index(2, 3)].map(
        (i) => (b.rowOf(i), b.colOf(i)),
      );
      expect(
        even,
        unorderedEquals([(1, 2), (1, 3), (2, 2), (2, 4), (3, 2), (3, 3)]),
      );
      final odd = b.neighbors[b.index(3, 3)].map(
        (i) => (b.rowOf(i), b.colOf(i)),
      );
      expect(
        odd,
        unorderedEquals([(2, 3), (2, 4), (3, 2), (3, 4), (4, 3), (4, 4)]),
      );
    });

    test('neighbourhood is symmetric', () {
      final b = Board.forShape(BoardShape.hex);
      for (var i = 0; i < b.length; i++) {
        for (final n in b.neighbors[i]) {
          expect(b.neighbors[n], contains(i));
        }
      }
    });

    test('a full interior cell explodes into all six neighbours', () async {
      final g = instantGame(const GameConfig(shape: BoardShape.hex));
      put(g, 5, 3, Player.red, 5);
      put(g, 0, 0, Player.blue, 1);
      g.moveCount = 2;
      await g.placeOrb(5, 3);
      expect(g.countAt(5, 3), 0);
      expect(g.board.orbsOf(Player.red), 6);
      for (final n in g.board.neighbors[g.board.index(5, 3)]) {
        expect(g.board.owners[n], Player.red);
      }
    });
  });

  group('3-4 players', () {
    const three = GameConfig(players: [Player.red, Player.blue, Player.green]);

    test('turns rotate through every player', () async {
      final g = instantGame(three);
      expect(g.currentPlayer, Player.red);
      await g.placeOrb(0, 0);
      expect(g.currentPlayer, Player.blue);
      await g.placeOrb(5, 5);
      expect(g.currentPlayer, Player.green);
      await g.placeOrb(9, 7);
      expect(g.currentPlayer, Player.red);
    });

    test(
      'an eliminated player is skipped and the last one left wins',
      () async {
        final g = instantGame(three);
        await g.placeOrb(0, 0); // red
        await g.placeOrb(0, 1); // blue
        await g.placeOrb(9, 7); // green
        await g.placeOrb(
          0,
          0,
        ); // red: corner explodes, captures blue's only cell
        expect(g.isAlive(Player.blue), isFalse);
        expect(g.winner, isNull);
        expect(g.currentPlayer, Player.green); // blue skipped
        await g.placeOrb(9, 7); // green: corner explodes
        expect(g.currentPlayer, Player.red);
        expect(g.alivePlayers, [Player.red, Player.green]);
      },
    );

    test('the game stops once the only human is out', () async {
      // Blue is the human; red and green are scripted CPUs.
      final script = [(0, 0), (9, 7), (0, 0), (5, 5)];
      var calls = 0;
      final g = GameState(
        config: const GameConfig(
          players: [Player.red, Player.blue, Player.green],
          cpu: {Player.red, Player.green},
        ),
        clock: () => 0,
        delay: (_) async {},
        chooseMove: (b, me, ps) async {
          final (r, c) = script[calls++];
          return b.index(r, c);
        },
      );
      await g.cpuTurn; // red (0,0)
      await g.placeOrb(0, 1); // blue, next to red's corner
      await g.cpuTurn; // green (9,7)
      await g.cpuTurn; // red (0,0): explodes and takes blue's only cell
      expect(g.humansOut, isTrue);
      expect(g.isOver, isTrue);
      expect(g.winner, isNull); // red and green are both still in
      expect(g.isCpuTurn, isFalse);
      await g.cpuTurn;
      expect(calls, 3); // no CPU kept playing
      expect(g.canPlace(5, 5), isFalse);

      g.newGame();
      expect(g.isOver, isFalse);
    });

    test('CPU-only games play on to a winner', () {
      final g = instantGame(
        const GameConfig(
          players: [Player.red, Player.blue, Player.green],
          cpu: {Player.red, Player.blue, Player.green},
        ),
      );
      g.moveCount = 3;
      put(g, 0, 0, Player.red, 1);
      expect(g.humansOut, isFalse);
      g.newGame(const GameConfig()); // abandon the scheduled CPU turns
    });
  });

  group('CPU', () {
    test('plays its turn after a human move', () async {
      final thinking = Completer<int?>();
      final g = GameState(
        config: const GameConfig(cpu: {Player.blue}),
        clock: () => 0,
        delay: (_) async {},
        chooseMove: (b, me, ps) => thinking.future,
      );
      await g.placeOrb(0, 0);
      expect(g.isCpuTurn, isTrue);
      expect(g.canPlace(5, 5), isFalse); // humans wait
      thinking.complete(chooseMove(g.board, Player.blue, g.alivePlayers));
      await g.cpuTurn;
      expect(g.moveCount, 2);
      expect(g.board.orbsOf(Player.blue), 1);
      expect(g.currentPlayer, Player.red);
    });

    test('plays first when it holds the first seat', () async {
      final g = instantGame(const GameConfig(cpu: {Player.red}));
      await g.cpuTurn;
      expect(g.moveCount, 1);
      expect(g.currentPlayer, Player.blue);
    });

    test('a new game abandons a CPU turn in progress', () async {
      final g = instantGame(const GameConfig(cpu: {Player.blue}));
      await g.placeOrb(0, 0);
      g.newGame(const GameConfig());
      await g.cpuTurn;
      expect(g.moveCount, 0);
      expect(g.board.orbsOf(Player.blue), 0);
    });

    test('AI takes a move that wipes the opponent out', () {
      final b = Board.forShape(BoardShape.square);
      b.owners[b.index(0, 0)] = Player.red;
      b.counts[b.index(0, 0)] = 1;
      b.owners[b.index(0, 1)] = Player.blue;
      b.counts[b.index(0, 1)] = 1;
      b.owners[b.index(5, 5)] = Player.red;
      b.counts[b.index(5, 5)] = 1;
      expect(
        chooseMove(b, Player.red, [Player.red, Player.blue]),
        b.index(0, 0),
      );
    });

    test('AI does not feed a loaded opponent cell', () {
      // Blue's corner is about to explode; placing on (1,0) next to it just hands it over.
      final b = Board.forShape(BoardShape.square);
      b.owners[b.index(0, 0)] = Player.blue;
      b.counts[b.index(0, 0)] = 1;
      b.owners[b.index(9, 7)] = Player.red;
      b.counts[b.index(9, 7)] = 1;
      for (var k = 0; k < 20; k++) {
        final move = chooseMove(b, Player.red, [Player.red, Player.blue]);
        expect(move, isNot(anyOf(b.index(0, 1), b.index(1, 0))));
      }
    });
  });
}
