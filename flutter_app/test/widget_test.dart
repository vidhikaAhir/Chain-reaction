import 'package:chain_reaction/game.dart';
import 'package:chain_reaction/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The board's ticker never idles, so pumpAndSettle can't be used: run one frame to
/// start any transition, then jump past it.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('renders without overflow at $size and takes a move', (
      tester,
    ) async {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const ChainReactionApp(initialConfig: GameConfig()),
      );
      expect(find.text("Red's turn"), findsOneWidget);
      expect(find.text('New Game'), findsOneWidget);
      expect(find.bySemanticsLabel('Row 1 Column 1, empty'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Row 1 Column 1, empty'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.bySemanticsLabel('Row 1 Column 1, Red, 1 orb'),
        findsOneWidget,
      );
      expect(find.text("Blue's turn"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('4-player hex board renders without overflow at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const ChainReactionApp(
          initialConfig: GameConfig(
            shape: BoardShape.hex,
            players: Player.values,
          ),
        ),
      );
      expect(find.bySemanticsLabel('Row 6 Column 4, empty'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Row 6 Column 4, empty'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text("Blue's turn"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    for (final shape in BoardShape.values) {
      testWidgets('large ${shape.name} board fits at $size', (tester) async {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ChainReactionApp(
            initialConfig: GameConfig(shape: shape, size: BoardSize.large),
          ),
        );
        final (rows, cols) = BoardSize.large.dimensions(shape);
        final corner = find.bySemanticsLabel('Row $rows Column $cols, empty');
        expect(corner, findsOneWidget);
        final rect = tester.getRect(corner);
        expect(rect.width, greaterThan(12)); // still tappable
        expect(rect.right, lessThanOrEqualTo(size.width));
        expect(rect.bottom, lessThanOrEqualTo(size.height));
        await tester.tap(corner);
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text("Blue's turn"), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('New Game opens the setup sheet and starts a hex game', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ChainReactionApp(initialConfig: GameConfig()),
    );
    await tester.tap(find.text('New Game'));
    await settle(tester);
    await tester.tap(find.text('Hex'));
    await settle(tester); // grid labels follow the shape
    await tester.tap(find.text('3'));
    await tester.tap(find.text('8 × 13'));
    await settle(tester);
    expect(find.text('Green'), findsOneWidget);
    await tester.ensureVisible(find.text('Start'));
    await settle(tester);
    await tester.tap(find.text('Start'));
    await settle(tester);
    // Large hex board: 8 wide, 13 tall.
    expect(find.bySemanticsLabel('Row 13 Column 8, empty'), findsOneWidget);
  });
}
