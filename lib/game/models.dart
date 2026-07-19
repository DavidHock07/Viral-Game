import 'dart:math' as math;

/// Board dimensions. Portrait-friendly grid.
const int kCols = 6;
const int kRows = 8;

/// Highest tier a block can reach. Reaching it is the aspirational goal.
const int kMaxTier = 8;

/// Neon palette, indexed by tier (index 0 is unused).
/// Values are 0xAARRGGBB.
const List<int> kTierColors = <int>[
  0xFF1E293B, // 0 - unused / background-ish
  0xFF22D3EE, // 1 - cyan
  0xFF4ADE80, // 2 - green
  0xFFFACC15, // 3 - yellow
  0xFFFB923C, // 4 - orange
  0xFFFB7185, // 5 - rose
  0xFFA78BFA, // 6 - violet
  0xFF60A5FA, // 7 - blue
  0xFFFDE68A, // 8 - gold (max)
];

/// A single block living in the grid. Holds both logical state (tier) and a
/// little visual state (animRow, pop) so the painter can animate smoothly
/// while the logic stays position-based.
class Cell {
  int tier;
  bool rainbow;

  /// Column the cell currently lives in (never changes after placement).
  int col;

  /// Animated row position. Eases toward the true grid row each frame, which
  /// gives free, smooth falling for drops, gravity and cascades.
  double animRow;

  /// Merge flash, 1.0 right after a merge, decays to 0.
  double pop;

  /// Spawn scale, grows from 0 to 1 when a block first appears.
  double appear;

  Cell({
    required this.tier,
    required this.col,
    required double startRow,
    this.rainbow = false,
  })  : animRow = startRow,
        pop = 0.0,
        appear = 0.0;

  int get color => rainbow ? 0xFFFFFFFF : kTierColors[tier];
}

/// A merge that happened during one resolve wave. The UI uses [consumed] to
/// throw particles and [points] to float score popups.
class MergeEvent {
  final int row;
  final int col;
  final int newTier;
  final bool newRainbow;
  final List<math.Point<int>> consumed;
  final int points;
  final int combo;

  MergeEvent({
    required this.row,
    required this.col,
    required this.newTier,
    required this.newRainbow,
    required this.consumed,
    required this.points,
    required this.combo,
  });
}

/// Result of a single resolve wave.
class ResolveResult {
  final List<MergeEvent> merges;
  final int gainedPoints;
  ResolveResult(this.merges, this.gainedPoints);
  bool get hasMerges => merges.isNotEmpty;
}
