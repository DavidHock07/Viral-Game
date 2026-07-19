import 'package:flutter/material.dart';

import '../game/models.dart';
import 'fx.dart';

/// Draws the whole play area: background panel, grid guides, blocks (with neon
/// glow, merge flash and spawn scaling), the aim ghost, particles and popups.
class BoardPainter extends CustomPainter {
  final List<List<Cell?>> grid;
  final double cell;
  final double boardLeft;
  final double boardTop;
  final Offset shake;
  final List<Particle> particles;
  final List<ScorePopup> popups;
  final int hoverCol;
  final int previewTier;
  final bool previewRainbow;
  final bool showGhost;

  BoardPainter({
    required this.grid,
    required this.cell,
    required this.boardLeft,
    required this.boardTop,
    required this.shake,
    required this.particles,
    required this.popups,
    required this.hoverCol,
    required this.previewTier,
    required this.previewRainbow,
    required this.showGhost,
    required Listenable repaint,
  }) : super(repaint: repaint);

  double get boardW => cell * kCols;
  double get boardH => cell * kRows;

  Offset _cellCenter(int col, double animRow) => Offset(
        boardLeft + shake.dx + col * cell + cell / 2,
        boardTop + shake.dy + animRow * cell + cell / 2,
      );

  @override
  void paint(Canvas canvas, Size size) {
    // Panel behind the grid.
    final panel = Rect.fromLTWH(
      boardLeft + shake.dx - 8,
      boardTop + shake.dy - 8,
      boardW + 16,
      boardH + 16,
    );
    final panelRRect = RRect.fromRectAndRadius(panel, const Radius.circular(20));
    canvas.drawRRect(
      panelRRect,
      Paint()..color = const Color(0xFF0B1120),
    );
    canvas.drawRRect(
      panelRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0x22FFFFFF),
    );

    // Faint grid guides.
    final guide = Paint()
      ..color = const Color(0x0DFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (int r = 0; r <= kRows; r++) {
      final y = boardTop + shake.dy + r * cell;
      canvas.drawLine(
        Offset(boardLeft + shake.dx, y),
        Offset(boardLeft + shake.dx + boardW, y),
        guide,
      );
    }
    for (int c = 0; c <= kCols; c++) {
      final x = boardLeft + shake.dx + c * cell;
      canvas.drawLine(
        Offset(x, boardTop + shake.dy),
        Offset(x, boardTop + shake.dy + boardH),
        guide,
      );
    }

    // Aim ghost: highlight the target column + landing outline.
    if (showGhost && hoverCol >= 0 && hoverCol < kCols) {
      final colX = boardLeft + shake.dx + hoverCol * cell;
      canvas.drawRect(
        Rect.fromLTWH(colX, boardTop + shake.dy, cell, boardH),
        Paint()..color = const Color(0x14FFFFFF),
      );
      // Landing slot.
      int landing = -1;
      for (int r = kRows - 1; r >= 0; r--) {
        if (grid[r][hoverCol] == null) {
          landing = r;
          break;
        }
      }
      if (landing >= 0) {
        final ghostColor =
            previewRainbow ? Colors.white : Color(kTierColors[previewTier]);
        final rect = _blockRect(hoverCol, landing.toDouble(), 1.0);
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(cell * 0.22)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = ghostColor.withOpacity(0.55),
        );
      }
    }

    // Blocks.
    for (int r = 0; r < kRows; r++) {
      for (int c = 0; c < kCols; c++) {
        final cellObj = grid[r][c];
        if (cellObj != null) _drawBlock(canvas, cellObj);
      }
    }

    // Particles.
    for (final p in particles) {
      final o = Offset(
        boardLeft + shake.dx + p.pos.dx,
        boardTop + shake.dy + p.pos.dy,
      );
      final paint = Paint()
        ..color = p.color.withOpacity(0.9 * p.t)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
      canvas.drawCircle(o, p.size * (0.5 + 0.5 * p.t), paint);
    }

    // Score popups.
    for (final pop in popups) {
      final o = Offset(
        boardLeft + shake.dx + pop.pos.dx,
        boardTop + shake.dy + pop.pos.dy,
      );
      _drawText(
        canvas,
        pop.text,
        o,
        color: pop.color.withOpacity(pop.t),
        size: 20 * pop.scale,
        bold: true,
        center: true,
        glow: true,
      );
    }
  }

  Rect _blockRect(int col, double animRow, double scale) {
    final center = _cellCenter(col, animRow);
    final s = cell * 0.9 * scale;
    return Rect.fromCenter(center: center, width: s, height: s);
  }

  void _drawBlock(Canvas canvas, Cell block) {
    final appear = Curves.easeOutBack.transform(block.appear.clamp(0.0, 1.0));
    final scale = (0.2 + 0.8 * appear) * (1.0 + 0.18 * block.pop);
    final rect = _blockRect(block.col, block.animRow, scale);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(cell * 0.22));

    final base = Color(block.color);

    // Outer neon glow.
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = base.withOpacity(0.55)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 10 + 8 * block.pop),
    );

    // Body — vertical gradient for a glossy look.
    final grad = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color.lerp(base, Colors.white, 0.35)!,
        base,
        Color.lerp(base, Colors.black, 0.28)!,
      ],
      stops: const [0.0, 0.5, 1.0],
    );
    canvas.drawRRect(
      rrect,
      Paint()..shader = grad.createShader(rect),
    );

    // Merge flash overlay.
    if (block.pop > 0.01) {
      canvas.drawRRect(
        rrect,
        Paint()..color = Colors.white.withOpacity(0.6 * block.pop),
      );
    }

    // Top highlight.
    final hi = Rect.fromLTWH(
      rect.left + rect.width * 0.14,
      rect.top + rect.height * 0.12,
      rect.width * 0.72,
      rect.height * 0.26,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(hi, Radius.circular(cell * 0.16)),
      Paint()..color = Colors.white.withOpacity(0.22),
    );

    // Label: tier number, or star for rainbow.
    if (block.rainbow) {
      _drawText(
        canvas,
        '★',
        rect.center,
        color: Colors.white,
        size: cell * 0.5 * scale,
        bold: true,
        center: true,
        glow: true,
      );
    } else {
      final labelColor =
          block.tier == 8 ? const Color(0xFF7C4A03) : Colors.white;
      _drawText(
        canvas,
        '${block.tier}',
        rect.center,
        color: labelColor.withOpacity(0.92),
        size: cell * 0.42 * scale,
        bold: true,
        center: true,
      );
    }
  }

  void _drawText(
    Canvas canvas,
    String text,
    Offset at, {
    required Color color,
    required double size,
    bool bold = false,
    bool center = false,
    bool glow = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
          shadows: glow
              ? [Shadow(color: color, blurRadius: 12)]
              : const <Shadow>[],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final o = center ? at - Offset(tp.width / 2, tp.height / 2) : at;
    tp.paint(canvas, o);
  }

  @override
  bool shouldRepaint(covariant BoardPainter old) => true;
}
