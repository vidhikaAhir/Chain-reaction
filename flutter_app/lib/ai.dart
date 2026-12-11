// Computer opponent. Pure Dart so it can run in a background isolate.

import 'dart:math';

import 'board.dart';
import 'player.dart';

const double _win = 1e6;

/// Picks a cell for [me] to play. Tries every legal move, plays the chain out,
/// assumes the next player answers with the reply that hurts [me] most, and keeps
/// the move whose worst case scores best. [players] are the players still in the
/// game, in turn order. Returns null only if [me] has no legal move.
int? chooseMove(
  Board board,
  Player me,
  List<Player> players, {
  Random? random,
}) {
  final rng = random ?? Random();
  final next = _nextAfter(me, players);
  final opponentsOnBoard = players.any((p) => p != me && board.orbsOf(p) > 0);

  int? best;
  var bestScore = double.negativeInfinity;
  var ties = 0;
  for (var i = 0; i < board.length; i++) {
    if (!board.canPlace(i, me)) continue;
    final after = board.copy()
      ..place(i, me)
      ..resolve();

    final double score;
    if (opponentsOnBoard && after.soleOwner() == me) {
      score = _win; // wipes everyone out
    } else if (next == null) {
      score = evaluate(after, me);
    } else {
      score = _worstReply(after, me, next);
    }

    if (score > bestScore) {
      best = i;
      bestScore = score;
      ties = 1;
    } else if (score == bestScore && rng.nextInt(++ties) == 0) {
      best = i; // pick uniformly among equally good moves
    }
  }
  return best;
}

Player? _nextAfter(Player me, List<Player> players) {
  if (players.length < 2) return null;
  final i = players.indexOf(me);
  return players[(i + 1) % players.length];
}

double _worstReply(Board after, Player me, Player opponent) {
  var worst = double.infinity;
  for (var j = 0; j < after.length; j++) {
    if (!after.canPlace(j, opponent)) continue;
    final reply = after.copy()
      ..place(j, opponent)
      ..resolve();
    final score = reply.orbsOf(me) == 0 ? -_win : evaluate(reply, me);
    if (score < worst) {
      worst = score;
      if (worst == -_win) break;
    }
  }
  return worst == double.infinity ? evaluate(after, me) : worst;
}

/// How good [board] looks for [me]. Rewards orbs, safe corner/edge cells and
/// loaded cells, groups of loaded cells that can go off together, and penalises
/// cells sitting next to an opponent cell that is about to explode.
double evaluate(Board board, Player me) {
  var score = 0.0;
  final loaded = <int>{};
  for (var i = 0; i < board.length; i++) {
    if (board.owners[i] != me) continue;
    final cap = board.capacity(i);
    score += board.counts[i];

    var threatened = false;
    for (final n in board.neighbors[i]) {
      final o = board.owners[n];
      if (o != null && o != me && board.counts[n] == board.capacity(n) - 1) {
        threatened = true;
        break;
      }
    }
    if (threatened) {
      score -= board.maxCapacity + 1 - cap;
    } else {
      if (cap < board.maxCapacity) score += board.maxCapacity + 1 - cap;
      if (board.counts[i] == cap - 1) score += 2;
    }
    if (board.counts[i] == cap - 1) loaded.add(i);
  }

  // Connected groups of loaded cells explode as one.
  final seen = <int>{};
  for (final start in loaded) {
    if (!seen.add(start)) continue;
    var size = 0;
    final stack = [start];
    while (stack.isNotEmpty) {
      final i = stack.removeLast();
      size++;
      for (final n in board.neighbors[i]) {
        if (loaded.contains(n) && seen.add(n)) stack.add(n);
      }
    }
    if (size > 1) score += 2 * size;
  }
  return score;
}
