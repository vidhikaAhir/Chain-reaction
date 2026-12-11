import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'game.dart';
import 'hex_border.dart';
import 'palette.dart';

const _animation = Duration(milliseconds: 220);
const _card = Color(0xFF1E2136);
const _cardBorder = Color(0xFF2C3050);

/// Bottom sheet for setting up a game: board shape, number of players and who
/// plays each seat. Pops with the chosen [GameConfig].
class NewGameSheet extends StatefulWidget {
  const NewGameSheet({super.key, required this.initial});
  final GameConfig initial;

  @override
  State<NewGameSheet> createState() => _NewGameSheetState();
}

class _NewGameSheetState extends State<NewGameSheet> {
  late BoardShape _shape = widget.initial.shape;
  late BoardSize _size = widget.initial.size;
  late int _count = widget.initial.players.length;
  late final Set<Player> _cpu = {...widget.initial.cpu};

  List<Player> get _players => Player.values.take(_count).toList();

  void _start() {
    final players = _players;
    Navigator.of(context).pop(
      GameConfig(
        shape: _shape,
        size: _size,
        players: players,
        cpu: _cpu.where(players.contains).toSet(),
      ),
    );
  }

  /// Width × height, as people read a grid size.
  String _dims(BoardSize size) {
    final (rows, cols) = size.dimensions(_shape);
    return '$cols × $rows';
  }

  String get _summary {
    final players = _players;
    final cpus = players.where(_cpu.contains).length;
    final humans = players.length - cpus;
    String n(int k, String what) => '$k $what${k == 1 ? '' : 's'}';
    final who = cpus == 0
        ? n(humans, 'player')
        : humans == 0
        ? n(cpus, 'CPU')
        : '${n(humans, 'human')} vs ${n(cpus, 'CPU')}';
    return '$who · ${_dims(_size)} ${_shape == BoardShape.hex ? 'hex' : 'square'} board';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'New Game',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              "Pick a board and who's playing",
              style: TextStyle(fontSize: 15, color: Colors.white54),
            ),
            const _Section('Board'),
            Row(
              children: [
                for (final shape in BoardShape.values) ...[
                  if (shape != BoardShape.values.first)
                    const SizedBox(width: 12),
                  Expanded(
                    child: _BoardCard(
                      shape: shape,
                      selected: _shape == shape,
                      onTap: () => setState(() => _shape = shape),
                    ),
                  ),
                ],
              ],
            ),
            const _Section('Grid'),
            Row(
              children: [
                for (final size in BoardSize.values) ...[
                  if (size != BoardSize.values.first) const SizedBox(width: 10),
                  Expanded(
                    child: _Chip(
                      title: _dims(size),
                      detail: Text(
                        switch (size) {
                          BoardSize.small => 'Small',
                          BoardSize.classic => 'Classic',
                          BoardSize.large => 'Large',
                        },
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _size == size
                              ? Colors.white70
                              : Colors.white38,
                        ),
                      ),
                      semanticsLabel: '${_dims(size)} grid',
                      selected: _size == size,
                      onTap: () => setState(() => _size = size),
                    ),
                  ),
                ],
              ],
            ),
            const _Section('Players'),
            Row(
              children: [
                for (final n in [2, 3, 4]) ...[
                  if (n != 2) const SizedBox(width: 10),
                  Expanded(
                    child: _Chip(
                      title: '$n',
                      detail: _PlayerDots(count: n, selected: _count == n),
                      semanticsLabel: '$n players',
                      selected: _count == n,
                      onTap: () => setState(() => _count = n),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            AnimatedSize(
              duration: _animation,
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: Column(
                children: [
                  for (final p in _players)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: _SeatCard(
                        player: p,
                        cpu: _cpu.contains(p),
                        onChanged: (cpu) =>
                            setState(() => cpu ? _cpu.add(p) : _cpu.remove(p)),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            _StartButton(players: _players, onPressed: _start),
            const SizedBox(height: 10),
            Text(
              _summary,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Colors.white38),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 10, left: 2),
    child: Text(
      title.toUpperCase(),
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 1.4,
        color: Colors.white38,
      ),
    ),
  );
}

/// Shared look for selectable cards: brighter fill, white border and a soft
/// glow when selected.
BoxDecoration _selectable(bool selected, {Color glow = Colors.white}) =>
    BoxDecoration(
      color: selected ? Color.lerp(_card, glow, 0.08) : _card,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(
        color: selected ? glow.withValues(alpha: 0.85) : _cardBorder,
        width: selected ? 1.6 : 1,
      ),
      boxShadow: selected
          ? [BoxShadow(color: glow.withValues(alpha: 0.18), blurRadius: 16)]
          : const [],
    );

class _BoardCard extends StatelessWidget {
  const _BoardCard({
    required this.shape,
    required this.selected,
    required this.onTap,
  });

  final BoardShape shape;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hex = shape == BoardShape.hex;
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: _animation,
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
          decoration: _selectable(selected),
          child: Column(
            children: [
              SizedBox(
                height: 58,
                child: AnimatedOpacity(
                  duration: _animation,
                  opacity: selected ? 1 : 0.45,
                  child: _MiniBoard(hex: hex),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                hex ? 'Hex' : 'Square',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                hex ? 'Up to 6 neighbours' : 'Up to 4 neighbours',
                style: const TextStyle(fontSize: 12, color: Colors.white54),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A tiny 3×3 board in the player colours, as a preview of the board shape.
class _MiniBoard extends StatelessWidget {
  const _MiniBoard({required this.hex});
  final bool hex;

  static const _fill = [
    [Player.red, null, Player.blue],
    [null, Player.green, null],
    [Player.yellow, null, Player.red],
  ];

  @override
  Widget build(BuildContext context) {
    const gap = 3.0;
    final cell = hex ? 17.0 : 16.0;
    final cellH = hex ? cell * 2 / math.sqrt(3) : cell;
    final rowStep = hex ? cellH * 0.75 + gap : cell + gap;
    final width = 3 * (cell + gap) - gap + (hex ? (cell + gap) / 2 : 0);
    final height = 2 * rowStep + cellH;
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        children: [
          for (var r = 0; r < 3; r++)
            for (var c = 0; c < 3; c++)
              Positioned(
                left:
                    c * (cell + gap) + (hex && r.isOdd ? (cell + gap) / 2 : 0),
                top: r * rowStep,
                width: cell,
                height: cellH,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: switch (_fill[r][c]) {
                      final p? => p.color,
                      null => Colors.white.withValues(alpha: 0.12),
                    },
                    shape: hex
                        ? const HexBorder()
                        : RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(4),
                          ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// A selectable chip: a large [title] over a small [detail] line.
class _Chip extends StatelessWidget {
  const _Chip({
    required this.title,
    required this.detail,
    required this.semanticsLabel,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final Widget detail;
  final String semanticsLabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: semanticsLabel,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: _animation,
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          decoration: _selectable(selected),
          child: Column(
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: selected ? Colors.white : Colors.white60,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(height: 14, child: Center(child: detail)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayerDots extends StatelessWidget {
  const _PlayerDots({required this.count, required this.selected});
  final int count;
  final bool selected;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (final p in Player.values.take(count))
        Container(
          width: 8,
          height: 8,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? p.color : p.color.withValues(alpha: 0.35),
          ),
        ),
    ],
  );
}

class _SeatCard extends StatelessWidget {
  const _SeatCard({
    required this.player,
    required this.cpu,
    required this.onChanged,
  });

  final Player player;
  final bool cpu;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final color = player.color;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          colors: [Color.lerp(_card, color, 0.16)!, _card],
          stops: const [0, 0.6],
        ),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                center: const Alignment(-0.35, -0.4),
                colors: [player.highlight, color, player.deep],
                stops: const [0, 0.55, 1],
              ),
              boxShadow: [
                BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 10),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              player.name,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
          _SeatToggle(color: color, cpu: cpu, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// Two-way Human / CPU switch with a sliding thumb in the player's colour.
class _SeatToggle extends StatelessWidget {
  const _SeatToggle({
    required this.color,
    required this.cpu,
    required this.onChanged,
  });

  final Color color;
  final bool cpu;
  final ValueChanged<bool> onChanged;

  static const _width = 92.0;

  Widget _option(bool value, IconData icon, String label) {
    final on = cpu == value;
    return Expanded(
      child: Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onChanged(value),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: on ? Colors.white : Colors.white38),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: on ? Colors.white : Colors.white38,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _width * 2,
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: _animation,
            curve: Curves.easeOutCubic,
            alignment: cpu ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: _width - 3,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(17),
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: 0.35),
                    blurRadius: 8,
                  ),
                ],
              ),
            ),
          ),
          Positioned.fill(
            child: Row(
              children: [
                _option(false, Icons.person_rounded, 'Human'),
                _option(true, Icons.smart_toy_rounded, 'CPU'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-width button with a gradient through the colours of the players in the game.
class _StartButton extends StatelessWidget {
  const _StartButton({required this.players, required this.onPressed});
  final List<Player> players;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = [for (final p in players) p.color];
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onPressed,
        child: AnimatedContainer(
          duration: _animation,
          height: 56,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: LinearGradient(colors: colors),
            boxShadow: [
              for (final c in [colors.first, colors.last])
                BoxShadow(color: c.withValues(alpha: 0.3), blurRadius: 18),
            ],
          ),
          child: Container(
            // Darken the gradient a touch so white text stays readable on yellow.
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              color: Colors.black.withValues(alpha: 0.12),
              border: Border.all(color: Colors.white24),
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.play_arrow_rounded, color: Colors.white, size: 26),
                SizedBox(width: 6),
                Text(
                  'Start',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: 0.3,
                    shadows: [Shadow(color: Colors.black38, blurRadius: 4)],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
