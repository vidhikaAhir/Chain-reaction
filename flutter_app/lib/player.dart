/// Seats in turn order. A game uses the first 2, 3 or 4.
enum Player {
  red('Red'),
  blue('Blue'),
  green('Green'),
  yellow('Yellow');

  const Player(this.name);
  final String name;
}
