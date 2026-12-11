import 'package:flutter/material.dart';

import 'player.dart';

extension PlayerColors on Player {
  Color get color => switch (this) {
    Player.red => const Color.from(
      alpha: 1,
      red: 1.00,
      green: 0.30,
      blue: 0.36,
    ),
    Player.blue => const Color.from(
      alpha: 1,
      red: 0.25,
      green: 0.58,
      blue: 1.00,
    ),
    Player.green => const Color.from(
      alpha: 1,
      red: 0.20,
      green: 0.84,
      blue: 0.45,
    ),
    Player.yellow => const Color.from(
      alpha: 1,
      red: 1.00,
      green: 0.80,
      blue: 0.16,
    ),
  };

  /// Lit side of an orb.
  Color get highlight => switch (this) {
    Player.red => const Color.from(
      alpha: 1,
      red: 1.00,
      green: 0.80,
      blue: 0.72,
    ),
    Player.blue => const Color.from(
      alpha: 1,
      red: 0.78,
      green: 0.92,
      blue: 1.00,
    ),
    Player.green => const Color.from(
      alpha: 1,
      red: 0.80,
      green: 1.00,
      blue: 0.84,
    ),
    Player.yellow => const Color.from(
      alpha: 1,
      red: 1.00,
      green: 0.96,
      blue: 0.74,
    ),
  };

  /// Shadowed side of an orb.
  Color get deep => switch (this) {
    Player.red => const Color.from(
      alpha: 1,
      red: 0.50,
      green: 0.03,
      blue: 0.10,
    ),
    Player.blue => const Color.from(
      alpha: 1,
      red: 0.03,
      green: 0.14,
      blue: 0.50,
    ),
    Player.green => const Color.from(
      alpha: 1,
      red: 0.02,
      green: 0.34,
      blue: 0.13,
    ),
    Player.yellow => const Color.from(
      alpha: 1,
      red: 0.55,
      green: 0.33,
      blue: 0.00,
    ),
  };

  /// Secondary celebration colour.
  Color get accent => switch (this) {
    Player.red => const Color(0xFFFF9F0A),
    Player.blue => const Color(0xFF64D2FF),
    Player.green => const Color(0xFFFFD60A),
    Player.yellow => const Color(0xFFBF5AF2),
  };
}
