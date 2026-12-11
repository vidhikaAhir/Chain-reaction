import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'board_geometry.dart';
import 'board_painter.dart';
import 'celebration.dart';
import 'game.dart';
import 'hex_border.dart';
import 'new_game_sheet.dart';
import 'palette.dart';

void main() => runApp(const ChainReactionApp());

/// First launch: you (Red) against the computer (Blue).
const defaultConfig = GameConfig(cpu: {Player.blue});

class ChainReactionApp extends StatelessWidget {
  const ChainReactionApp({super.key, this.initialConfig = defaultConfig});
  final GameConfig initialConfig;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Chain Reaction',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(brightness: Brightness.dark, useMaterial3: true),
      home: GameScreen(initialConfig: initialConfig),
    );
  }
}

class GameScreen extends StatefulWidget {
  const GameScreen({super.key, this.initialConfig = defaultConfig});
  final GameConfig initialConfig;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen>
    with SingleTickerProviderStateMixin {
  late final GameState _game = GameState(config: widget.initialConfig);

  /// Ticks once per frame; the board and confetti painters repaint on it.
  final ValueNotifier<int> _frames = ValueNotifier(0);
  late final Ticker _ticker;

  int _seenMoves = 0;
  int _seenWaves = 0;
  bool _seenOver = false;

  @override
  void initState() {
    super.initState();
    _game.onChanged = _onGameChanged;
    _ticker = createTicker((_) => _frames.value++)..start();
  }

  @override
  void dispose() {
    _game.onChanged = null;
    _ticker.dispose();
    _frames.dispose();
    super.dispose();
  }

  void _onGameChanged() {
    if (_game.moveCount > _seenMoves) HapticFeedback.lightImpact();
    if (_game.waveCount > _seenWaves) HapticFeedback.selectionClick();
    if (_game.isOver && !_seenOver) {
      _game.winner != null
          ? HapticFeedback.successNotification()
          : HapticFeedback.heavyImpact();
    }
    _seenMoves = _game.moveCount;
    _seenWaves = _game.waveCount;
    _seenOver = _game.isOver;
    if (mounted) setState(() {});
  }

  Future<void> _openSetup() async {
    final config = await showModalBottomSheet<GameConfig>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFF15172A),
      builder: (_) => NewGameSheet(initial: _game.config),
    );
    if (config != null) _game.newGame(config);
  }

  @override
  Widget build(BuildContext context) {
    final winner = _game.winner;
    // Colour of whoever the screen is about right now: the winner, else the player to move.
    final target = (winner ?? _game.currentPlayer).color;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: target),
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeInOut,
          builder: (context, accent, _) {
            final color = accent ?? target;
            return Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(painter: _BackgroundPainter(color)),
                SafeArea(child: _layout(color)),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween(begin: 0.85, end: 1.0).animate(animation),
                      child: child,
                    ),
                  ),
                  child: _gameOverOverlay(),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _gameOverOverlay() {
    final winner = _game.winner;
    if (winner != null) {
      return CelebrationOverlay(
        key: ValueKey(winner),
        color: winner.color,
        accent: winner.accent,
        message: '${winner.name} wins!',
        clock: _game.clock,
        frames: _frames,
        onTap: () => _game.newGame(),
      );
    }
    if (!_game.humansOut) return const SizedBox.shrink();
    final config = _game.config;
    final humans = config.players.where((p) => !config.cpu.contains(p));
    return CelebrationOverlay(
      key: const ValueKey('humansOut'),
      color: const Color(0xFF3A3D52),
      accent: Colors.white,
      message: humans.length == 1 ? "You're out!" : 'All humans are out!',
      clock: _game.clock,
      frames: _frames,
      onTap: () => _game.newGame(),
      confetti: false,
    );
  }

  Widget _layout(Color accent) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final sideBySide =
            constraints.maxWidth > constraints.maxHeight ||
            constraints.maxHeight < 500;
        final header = _Header(game: _game, accent: accent);
        final controls = _Controls(onNewGame: _openSetup);
        final board = _Board(game: _game, accent: accent, frames: _frames);

        if (sideBySide) {
          // Short screens (phone landscape): side column so the grid gets the full height.
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                SizedBox(
                  width: math.min(260, constraints.maxWidth * 0.35),
                  child: Column(children: [header, const Spacer(), controls]),
                ),
                const SizedBox(width: 16),
                Expanded(child: board),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              header,
              const SizedBox(height: 12),
              Expanded(child: board),
              const SizedBox(height: 8),
              controls,
            ],
          ),
        );
      },
    );
  }
}

class _BackgroundPainter extends CustomPainter {
  _BackgroundPainter(this.accent);
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, const [
          Color.from(alpha: 1, red: 0.04, green: 0.05, blue: 0.10),
          Color.from(alpha: 1, red: 0.08, green: 0.09, blue: 0.16),
        ]),
    );
    void glow(Offset at, double radius, double alpha) => canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(at, radius, [
          accent.withValues(alpha: alpha),
          accent.withValues(alpha: 0),
        ]),
    );
    glow(rect.topCenter, 520, 0.30);
    glow(rect.bottomCenter, 420, 0.12);
  }

  @override
  bool shouldRepaint(_BackgroundPainter old) => old.accent != accent;
}

class _Header extends StatelessWidget {
  const _Header({required this.game, required this.accent});
  final GameState game;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    // The winner is announced by the celebration overlay only.
    final player = game.currentPlayer;
    final label = game.isOver
        ? 'Game over'
        : game.isCpuTurn
        ? '${player.name} is thinking…'
        : "${player.name}'s turn";
    final players = game.config.players;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            'Chain Reaction',
            style: TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w900,
              foreground: Paint()
                ..shader = ui.Gradient.linear(
                  Offset.zero,
                  const Offset(0, 40),
                  [Colors.white, Colors.white.withValues(alpha: 0.65)],
                ),
              shadows: [
                Shadow(color: accent.withValues(alpha: 0.5), blurRadius: 14),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: ShapeDecoration(
              color: accent.withValues(alpha: 0.16),
              shape: StadiumBorder(
                side: BorderSide(
                  color: accent.withValues(alpha: 0.65),
                  width: 1,
                ),
              ),
              shadows: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.4),
                  blurRadius: 12,
                  blurStyle: BlurStyle.outer,
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: accent, blurRadius: 6)],
                  ),
                ),
                const SizedBox(width: 10),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: Text(
                    label,
                    key: ValueKey(label),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (players.length > 2) ...[
          const SizedBox(height: 10),
          // Who is still in the game
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final p in players)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 300),
                    opacity: game.isAlive(p) ? 1 : 0.25,
                    child: Container(
                      width: p == player && !game.isOver ? 14 : 10,
                      height: p == player && !game.isOver ? 14 : 10,
                      decoration: BoxDecoration(
                        color: p.color,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _Board extends StatelessWidget {
  const _Board({
    required this.game,
    required this.accent,
    required this.frames,
  });
  final GameState game;
  final Color accent;
  final Listenable frames;

  static const double spacing = 5;
  static const double inset = 10; // board padding around the cells

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final geometry = BoardGeometry.fit(
          game.board,
          Size(
            constraints.maxWidth - 2 * inset,
            constraints.maxHeight - 2 * inset,
          ),
          spacing,
        );
        if (geometry.cellSize == 0) return const SizedBox.shrink();

        return Center(
          child: Container(
            padding: const EdgeInsets.all(inset),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.035),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: accent.withValues(alpha: 0.35),
                width: 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.25),
                  blurRadius: 24,
                  blurStyle: BlurStyle.outer,
                ),
              ],
            ),
            child: SizedBox.fromSize(
              size: geometry.size,
              child: Stack(
                children: [
                  for (var i = 0; i < game.board.length; i++)
                    Positioned.fromRect(
                      rect: geometry.tileRect(i),
                      child: _tile(i, geometry),
                    ),
                  IgnorePointer(
                    child: CustomPaint(
                      size: geometry.size,
                      painter: BoardPainter(
                        game: game,
                        geometry: geometry,
                        reduceMotion: reduceMotion,
                        repaint: frames,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _tile(int i, BoardGeometry geometry) {
    final board = game.board;
    final r = board.rowOf(i), c = board.colOf(i);
    final owner = board.owners[i];
    final count = board.counts[i];
    final orbs = count == 1 ? '1 orb' : '$count orbs';
    return _Tile(
      size: geometry.tileSize,
      hex: geometry.isHex,
      tint: owner?.color,
      capacity: board.capacity(i),
      enabled: game.canPlace(r, c),
      label:
          'Row ${r + 1} Column ${c + 1}, '
          '${owner == null ? 'empty' : '${owner.name}, $orbs'}',
      onTap: () => game.placeOrb(r, c),
    );
  }
}

class _Tile extends StatefulWidget {
  const _Tile({
    required this.size,
    required this.hex,
    required this.tint,
    required this.capacity,
    required this.enabled,
    required this.label,
    required this.onTap,
  });

  final Size size;
  final bool hex;
  final Color? tint;
  final int capacity;
  final bool enabled;
  final String label;
  final VoidCallback onTap;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final tint = widget.tint;
    final size = widget.size;
    final enabled = widget.enabled;
    if (!enabled) _pressed = false;

    final side = BorderSide(
      color:
          tint?.withValues(alpha: 0.40) ?? Colors.white.withValues(alpha: 0.10),
      width: 1,
    );
    final ShapeBorder shape = widget.hex
        ? HexBorder(side: side)
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(size.width * 0.24),
            side: side,
          );

    Widget tile = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _setPressed(true) : null,
      onTapUp: enabled ? (_) => _setPressed(false) : null,
      onTapCancel: () => _setPressed(false),
      onTap: enabled ? widget.onTap : null,
      child: AnimatedScale(
        scale: _pressed ? 0.9 : 1,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
          width: size.width,
          height: size.height,
          alignment: Alignment.topCenter,
          padding: EdgeInsets.only(top: size.height * (widget.hex ? 0.2 : 0.1)),
          decoration: ShapeDecoration(
            color:
                tint?.withValues(alpha: 0.14) ??
                Colors.white.withValues(alpha: 0.05),
            shape: shape,
          ),
          // Capacity indicator; shrinks with the tile on large boards.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < widget.capacity; i++) ...[
                  if (i > 0) const SizedBox(width: 2),
                  Container(
                    width: 3,
                    height: 3,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    // Hex tiles' bounding boxes overlap their neighbours: only accept taps inside the hexagon.
    if (widget.hex) {
      tile = ClipPath(
        clipper: const ShapeBorderClipper(shape: HexBorder()),
        child: tile,
      );
    }

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      excludeSemantics: true,
      onTap: enabled ? widget.onTap : null,
      child: tile,
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.onNewGame});
  final VoidCallback onNewGame;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton.icon(
        onPressed: onNewGame,
        icon: const Icon(Icons.sports_esports_outlined),
        label: const Text('New Game'),
        style: TextButton.styleFrom(
          foregroundColor: const Color(0xFF0A84FF),
          backgroundColor: Colors.white.withValues(alpha: 0.12),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
          iconSize: 22,
        ),
      ),
    );
  }
}
