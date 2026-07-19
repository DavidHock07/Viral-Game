import 'dart:math' as math;

import 'models.dart';

/// Pure game logic for CHAINDROP. No Flutter imports — fully unit-testable.
///
/// The grid is stored row-major: grid[row][col]. Row 0 is the TOP, row
/// kRows-1 is the BOTTOM. Gravity pulls blocks toward the bottom.
class GameState {
  final math.Random _rng;

  late List<List<Cell?>> grid;
  int score = 0;
  int best = 0;
  bool gameOver = false;

  /// The tier of the block the player is about to drop, and the one after it.
  int currentTier = 1;
  bool currentRainbow = false;
  int nextTier = 1;
  bool nextRainbow = false;

  /// Highest tier the player has ever created — drives the "reach tier 8" goal.
  int highestTierReached = 1;

  GameState({math.Random? rng}) : _rng = rng ?? math.Random() {
    _reset();
  }

  void reset() => _reset();

  void _reset() {
    grid = List<List<Cell?>>.generate(
      kRows,
      (_) => List<Cell?>.filled(kCols, null),
    );
    score = 0;
    gameOver = false;
    highestTierReached = 1;
    currentTier = _rollTier();
    currentRainbow = false;
    _rollNext();
  }

  // ---- Spawning -----------------------------------------------------------

  int _rollTier() {
    // Weighted toward low tiers. High tiers are earned through merging, not
    // handed out — that keeps the ladder aspirational.
    final r = _rng.nextInt(100);
    if (r < 52) return 1;
    if (r < 85) return 2;
    return 3;
  }

  void _rollNext() {
    // Rainbow wildcard becomes possible once the player is warmed up.
    if (score > 250 && _rng.nextDouble() < 0.05) {
      nextRainbow = true;
      nextTier = 1;
    } else {
      nextRainbow = false;
      nextTier = _rollTier();
    }
  }

  void _advanceQueue() {
    currentTier = nextTier;
    currentRainbow = nextRainbow;
    _rollNext();
  }

  // ---- Queries ------------------------------------------------------------

  /// Lowest empty row in [col], or -1 if the column is full.
  int dropRow(int col) {
    for (int r = kRows - 1; r >= 0; r--) {
      if (grid[r][col] == null) return r;
    }
    return -1;
  }

  bool get boardFull {
    for (int c = 0; c < kCols; c++) {
      if (grid[0][c] == null) return false;
    }
    return true;
  }

  // ---- Placing a block ----------------------------------------------------

  /// Places the current queued block in [col]. Returns the Cell that was
  /// placed (already in the grid), or null if the column was full.
  /// Does NOT resolve merges — the caller drives resolve waves so it can
  /// interleave animations.
  Cell? placeCurrent(int col) {
    final r = dropRow(col);
    if (r < 0) return null;
    final cell = Cell(
      tier: currentTier,
      col: col,
      startRow: -1.2, // starts just above the board and falls in
      rainbow: currentRainbow,
    );
    grid[r][col] = cell;
    _bumpHighest(cell.tier);
    _advanceQueue();
    return cell;
  }

  void _bumpHighest(int tier) {
    if (tier > highestTierReached) highestTierReached = tier;
  }

  // ---- Merge resolution ---------------------------------------------------

  /// Runs a single wave of merges across the whole board using [combo] as the
  /// score multiplier. Applies gravity afterwards. Returns what happened so
  /// the UI can spawn juice. Call repeatedly (increasing combo) until
  /// [ResolveResult.hasMerges] is false.
  ResolveResult resolveWave(int combo) {
    final groups = _findGroups();
    if (groups.isEmpty) return ResolveResult(const [], 0);

    final events = <MergeEvent>[];
    int gained = 0;

    for (final group in groups) {
      if (group.length < 3) continue;

      // Target cell = lowest (max row) member, so the merged block settles low.
      math.Point<int> target = group.first;
      for (final p in group) {
        if (p.y > target.y) target = p;
      }

      // Determine result tier from the highest non-rainbow member.
      int baseTier = 0;
      for (final p in group) {
        final cell = grid[p.y][p.x]!;
        if (!cell.rainbow && cell.tier > baseTier) baseTier = cell.tier;
      }
      if (baseTier == 0) baseTier = 1; // all-rainbow group (rare)
      final newTier = math.min(kMaxTier, baseTier + 1);

      final points = group.length * newTier * 10 * combo;
      gained += points;

      final consumed = <math.Point<int>>[];
      for (final p in group) {
        if (p == target) continue;
        consumed.add(p);
        grid[p.y][p.x] = null;
      }

      // Reuse the target cell as the survivor (keeps its animRow → smooth).
      final survivor = grid[target.y][target.x]!;
      survivor.tier = newTier;
      survivor.rainbow = false;
      survivor.pop = 1.0;
      _bumpHighest(newTier);

      events.add(MergeEvent(
        row: target.y,
        col: target.x,
        newTier: newTier,
        newRainbow: false,
        consumed: consumed,
        points: points,
        combo: combo,
      ));
    }

    score += gained;
    if (score > best) best = score;
    _applyGravity();
    return ResolveResult(events, gained);
  }

  /// Compacts each column downward after removals.
  void _applyGravity() {
    for (int c = 0; c < kCols; c++) {
      int write = kRows - 1;
      for (int r = kRows - 1; r >= 0; r--) {
        final cell = grid[r][c];
        if (cell != null) {
          if (write != r) {
            grid[write][c] = cell;
            grid[r][c] = null;
          }
          write--;
        }
      }
    }
  }

  /// Connected components (4-directional) of matchable cells.
  /// Two adjacent non-empty cells are matchable when they share a tier, or
  /// either is a rainbow wildcard.
  List<List<math.Point<int>>> _findGroups() {
    final seen = List<List<bool>>.generate(
      kRows,
      (_) => List<bool>.filled(kCols, false),
    );
    final groups = <List<math.Point<int>>>[];

    for (int r = 0; r < kRows; r++) {
      for (int c = 0; c < kCols; c++) {
        if (seen[r][c] || grid[r][c] == null) continue;
        final comp = <math.Point<int>>[];
        final stack = <math.Point<int>>[math.Point<int>(c, r)];
        seen[r][c] = true;
        while (stack.isNotEmpty) {
          final p = stack.removeLast();
          comp.add(p);
          final cur = grid[p.y][p.x]!;
          for (final d in const [
            [0, -1],
            [0, 1],
            [-1, 0],
            [1, 0],
          ]) {
            final nc = p.x + d[0];
            final nr = p.y + d[1];
            if (nc < 0 || nc >= kCols || nr < 0 || nr >= kRows) continue;
            if (seen[nr][nc]) continue;
            final other = grid[nr][nc];
            if (other == null) continue;
            final matches =
                cur.rainbow || other.rainbow || cur.tier == other.tier;
            if (!matches) continue;
            seen[nr][nc] = true;
            stack.add(math.Point<int>(nc, nr));
          }
        }
        if (comp.length >= 3) groups.add(comp);
      }
    }
    return groups;
  }

  /// Call after all resolve waves settle. Marks game over if no move remains.
  void checkGameOver() {
    if (boardFull) gameOver = true;
  }
}
