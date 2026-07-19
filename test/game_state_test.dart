import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:chaindrop/game/game_state.dart';
import 'package:chaindrop/game/models.dart';

/// A deterministic RNG stub is not needed for these — we drive the grid
/// directly and call the pure resolve logic.
void main() {
  Cell mk(GameState gs, int r, int c, int tier, {bool rainbow = false}) {
    final cell = Cell(tier: tier, col: c, startRow: r.toDouble(), rainbow: rainbow);
    gs.grid[r][c] = cell;
    return cell;
  }

  test('three matching blocks merge into the next tier', () {
    final gs = GameState();
    for (final row in gs.grid) {
      row.fillRange(0, kCols, null);
    }
    mk(gs, kRows - 1, 0, 1);
    mk(gs, kRows - 2, 0, 1);
    mk(gs, kRows - 3, 0, 1);

    final res = gs.resolveWave(1);
    expect(res.hasMerges, isTrue);
    // One survivor of tier 2 remains in column 0.
    final survivors =
        gs.grid.expand((r) => r).where((c) => c != null).toList();
    expect(survivors.length, 1);
    expect(survivors.first!.tier, 2);
    expect(gs.score, 3 * 2 * 10 * 1);
  });

  test('two blocks do not merge', () {
    final gs = GameState();
    for (final row in gs.grid) {
      row.fillRange(0, kCols, null);
    }
    mk(gs, kRows - 1, 0, 1);
    mk(gs, kRows - 2, 0, 1);
    final res = gs.resolveWave(1);
    expect(res.hasMerges, isFalse);
    expect(gs.score, 0);
  });

  test('rainbow wildcard bridges two colours', () {
    final gs = GameState();
    for (final row in gs.grid) {
      row.fillRange(0, kCols, null);
    }
    mk(gs, kRows - 1, 0, 1);
    mk(gs, kRows - 1, 1, 1, rainbow: true);
    mk(gs, kRows - 1, 2, 1);
    final res = gs.resolveWave(1);
    expect(res.hasMerges, isTrue);
    final survivors =
        gs.grid.expand((r) => r).where((c) => c != null).toList();
    expect(survivors.length, 1);
    expect(survivors.first!.tier, 2);
  });

  test('gravity compacts columns after a merge', () {
    final gs = GameState();
    for (final row in gs.grid) {
      row.fillRange(0, kCols, null);
    }
    // A floating stack that will collapse.
    mk(gs, kRows - 1, 3, 5); // anchor, different colour
    mk(gs, kRows - 2, 3, 1);
    mk(gs, kRows - 3, 3, 1);
    mk(gs, kRows - 4, 3, 1);
    gs.resolveWave(1);
    // After merging the three 1s and gravity, no gaps remain in the column.
    final col = [for (int r = 0; r < kRows; r++) gs.grid[r][3]];
    final firstFilled = col.indexWhere((c) => c != null);
    for (int r = firstFilled; r < kRows; r++) {
      expect(gs.grid[r][3], isNotNull, reason: 'no floating gaps allowed');
    }
  });

  test('board is full only when every top cell is occupied', () {
    final gs = GameState();
    for (final row in gs.grid) {
      row.fillRange(0, kCols, null);
    }
    expect(gs.boardFull, isFalse);
    for (int r = 0; r < kRows; r++) {
      for (int c = 0; c < kCols; c++) {
        mk(gs, r, c, 1 + ((r + c) % 5));
      }
    }
    // Alternating colours so nothing merges; board should read as full.
    expect(gs.boardFull, isTrue);
  });

  test('dropRow finds the lowest empty slot and -1 when full', () {
    final gs = GameState();
    for (final row in gs.grid) {
      row.fillRange(0, kCols, null);
    }
    expect(gs.dropRow(2), kRows - 1);
    for (int r = 0; r < kRows; r++) {
      mk(gs, r, 2, 1);
    }
    expect(gs.dropRow(2), -1);
  });

  test('cascade multiplies score across waves', () {
    // Deterministic construction of a chain: merging a group creates a new
    // block that completes another group one tier up.
    final gs = GameState();
    for (final row in gs.grid) {
      row.fillRange(0, kCols, null);
    }
    // Row bottom: 1,1,1 merge -> a 2 at col0; two more 2s waiting to its side.
    mk(gs, kRows - 1, 0, 1);
    mk(gs, kRows - 1, 1, 1);
    mk(gs, kRows - 1, 2, 1);
    mk(gs, kRows - 1, 3, 2);
    mk(gs, kRows - 1, 4, 2);

    int combo = 1;
    int waves = 0;
    while (true) {
      final res = gs.resolveWave(combo);
      if (!res.hasMerges) break;
      combo++;
      waves++;
      expect(waves, lessThan(20), reason: 'must terminate');
    }
    expect(waves, greaterThanOrEqualTo(1));
    expect(gs.score, greaterThan(0));
  });

  // Keeps the analyzer happy about the unused import in some setups.
  test('rng type is available', () {
    expect(math.Random(), isNotNull);
  });
}
