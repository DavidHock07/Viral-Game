import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../audio/sound.dart';
import '../game/game_state.dart';
import '../game/models.dart';
import 'board_painter.dart';
import 'fx.dart';

enum Phase { menu, playing, dropping, resolving, gameOver }

class GamePage extends StatefulWidget {
  const GamePage({super.key});

  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage>
    with SingleTickerProviderStateMixin {
  final GameState gs = GameState();
  final math.Random rng = math.Random();
  final SoundEngine sound = SoundEngine();
  final List<Particle> particles = [];
  final List<ScorePopup> popups = [];

  // Odometer: displayed score eases up toward the real score (slot-machine roll).
  double _shownScore = 0;
  double _scorePulse = 0;

  late final AnimationController _ctrl;
  final Stopwatch _clock = Stopwatch();
  double _lastT = 0;

  Phase phase = Phase.menu;

  // Board layout (computed each build).
  double cell = 20, boardLeft = 0, boardTop = 0;

  // Input aim.
  int hoverCol = -1;
  bool aiming = false;

  // Resolve cascade state.
  int _waveCombo = 1;
  int _peakCombo = 1;
  double _phaseTimer = 0;

  // Juice.
  double _shakeMag = 0;
  Offset _shake = Offset.zero;
  double _comboFlash = 0;
  String _comboFlashText = '';

  static const String _bestKey = 'chaindrop_best';

  @override
  void initState() {
    super.initState();
    _loadBest();
    sound.init();
    _ctrl = AnimationController(vsync: this, duration: const Duration(days: 1))
      ..addListener(_onTick);
    _clock.start();
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    sound.dispose();
    super.dispose();
  }

  Future<void> _loadBest() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final b = prefs.getInt(_bestKey) ?? 0;
      if (mounted) setState(() => gs.best = b);
    } catch (_) {
      // Persistence unavailable (e.g. plugin not registered) — run anyway.
    }
  }

  Future<void> _saveBest() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_bestKey, gs.best);
    } catch (_) {}
  }

  // ---- Game loop ----------------------------------------------------------

  void _onTick() {
    final now = _clock.elapsedMicroseconds / 1e6;
    double dt = now - _lastT;
    _lastT = now;
    if (dt <= 0) return;
    if (dt > 0.05) dt = 0.05; // clamp after stalls

    _updateAnimations(dt);
    _updatePhase(dt);
    setState(() {}); // lightweight tree; painter reads updated state
  }

  void _updateAnimations(double dt) {
    // Ease each block toward its true grid row + decay flashes.
    for (int r = 0; r < kRows; r++) {
      for (int c = 0; c < kCols; c++) {
        final b = gs.grid[r][c];
        if (b == null) continue;
        final target = r.toDouble();
        b.animRow += (target - b.animRow) * math.min(1.0, dt * 15);
        if ((b.animRow - target).abs() < 0.002) b.animRow = target;
        if (b.pop > 0) b.pop = math.max(0, b.pop - dt * 3.2);
        if (b.appear < 1) b.appear = math.min(1, b.appear + dt * 6);
      }
    }

    for (final p in particles) {
      p.update(dt);
    }
    particles.removeWhere((p) => p.dead);

    for (final p in popups) {
      p.update(dt);
    }
    popups.removeWhere((p) => p.dead);

    // Screen shake decays.
    _shakeMag *= math.exp(-dt * 9);
    if (_shakeMag < 0.3) _shakeMag = 0;
    _shake = _shakeMag == 0
        ? Offset.zero
        : Offset(
            (rng.nextDouble() * 2 - 1) * _shakeMag,
            (rng.nextDouble() * 2 - 1) * _shakeMag,
          );

    if (_comboFlash > 0) _comboFlash = math.max(0, _comboFlash - dt * 1.6);

    // Odometer: roll the displayed score up toward the true score.
    final target = gs.score.toDouble();
    if (_shownScore != target) {
      _shownScore += (target - _shownScore) * math.min(1.0, dt * 7);
      if ((_shownScore - target).abs() < 0.6) _shownScore = target;
    }
    if (_scorePulse > 0) _scorePulse = math.max(0, _scorePulse - dt * 2.2);
  }

  void _updatePhase(double dt) {
    switch (phase) {
      case Phase.dropping:
        _phaseTimer -= dt;
        if (_phaseTimer <= 0) {
          phase = Phase.resolving;
          _phaseTimer = 0.06;
          _waveCombo = 1;
          _peakCombo = 1;
          sound.land(); // block just settled into the stack
        }
        break;
      case Phase.resolving:
        _phaseTimer -= dt;
        if (_phaseTimer <= 0) {
          final prevHighest = gs.highestTierReached;
          final result = gs.resolveWave(_waveCombo);
          if (result.hasMerges) {
            _applyMergeJuice(result.merges);
            // A brand-new top tier (or hitting the golden 8) is a jackpot.
            final topTier = _maxNewTier(result.merges);
            if (gs.highestTierReached > prevHighest || topTier >= kMaxTier) {
              sound.jackpot();
            }
            _peakCombo = math.max(_peakCombo, _waveCombo);
            _waveCombo++;
            _phaseTimer = 0.22; // let gravity settle before next wave
          } else {
            // Cascade finished.
            phase = Phase.playing;
            gs.checkGameOver();
            if (gs.gameOver) {
              phase = Phase.gameOver;
              _saveBest();
              _heavy();
              sound.gameOver();
            }
          }
        }
        break;
      default:
        break;
    }
  }

  void _applyMergeJuice(List<MergeEvent> merges) {
    int totalPoints = 0;
    for (final m in merges) {
      totalPoints += m.points;
      final color = Color(kTierColors[m.newTier]);
      // Particles at every consumed cell.
      for (final p in m.consumed) {
        final at = Offset(p.x * cell + cell / 2, p.y * cell + cell / 2);
        particles.addAll(burst(at, color, 7, rng));
      }
      // Extra sparkle at the merge point.
      final mp = Offset(m.col * cell + cell / 2, m.row * cell + cell / 2);
      particles.addAll(burst(mp, Colors.white, 5, rng));
      popups.add(ScorePopup(
        pos: mp,
        text: '+${m.points}',
        color: color,
        scale: 1.0 + math.min(1.2, m.points / 500),
      ));
    }

    final combo = _waveCombo;
    _shakeMag = math.min(
        22, _shakeMag + 3 + combo * 2.2 + math.min(10, totalPoints / 260));
    _scorePulse = 1.0;

    sound.merge(combo);
    if (combo >= 2) {
      _comboFlash = 1.0;
      _comboFlashText = 'COMBO x$combo';
      sound.combo(combo);
      _medium();
    } else {
      _light();
    }
  }

  int _maxNewTier(List<MergeEvent> merges) {
    int t = 0;
    for (final m in merges) {
      if (m.newTier > t) t = m.newTier;
    }
    return t;
  }

  // ---- Input --------------------------------------------------------------

  int _colFromX(double localX) {
    final x = localX - boardLeft;
    final c = (x / cell).floor();
    return c.clamp(0, kCols - 1);
  }

  void _pointerDown(Offset local) {
    if (phase != Phase.playing) return;
    aiming = true;
    hoverCol = _colFromX(local.dx);
  }

  void _pointerMove(Offset local) {
    if (!aiming || phase != Phase.playing) return;
    hoverCol = _colFromX(local.dx);
  }

  void _pointerUp() {
    if (phase != Phase.playing || !aiming) {
      aiming = false;
      return;
    }
    aiming = false;
    final col = hoverCol;
    hoverCol = -1;
    if (col < 0) return;
    if (gs.dropRow(col) < 0) return; // column full
    final placed = gs.placeCurrent(col);
    if (placed == null) return;
    phase = Phase.dropping;
    _phaseTimer = 0.16;
    sound.drop();
    _light();
  }

  // ---- Haptics (mobile only; silently ignored elsewhere) ------------------

  void _light() {
    HapticFeedback.selectionClick();
  }

  void _medium() {
    HapticFeedback.mediumImpact();
  }

  void _heavy() {
    HapticFeedback.heavyImpact();
  }

  // ---- Flow ---------------------------------------------------------------

  void _startGame() {
    sound.button();
    setState(() {
      gs.reset();
      particles.clear();
      popups.clear();
      _shakeMag = 0;
      _comboFlash = 0;
      _shownScore = 0;
      _scorePulse = 0;
      hoverCol = -1;
      phase = Phase.playing;
    });
  }

  // ---- Build --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return Scaffold(
      backgroundColor: const Color(0xFF05070D),
      body: LayoutBuilder(
        builder: (context, constraints) {
          _computeLayout(constraints.maxWidth, constraints.maxHeight);
          return Stack(
            children: [
              // Background glow.
              const _BackgroundGlow(),

              // The board.
              Positioned.fill(
                child: Listener(
                  onPointerDown: (e) => _pointerDown(e.localPosition),
                  onPointerMove: (e) => _pointerMove(e.localPosition),
                  onPointerUp: (_) => _pointerUp(),
                  onPointerCancel: (_) => aiming = false,
                  child: CustomPaint(
                    painter: BoardPainter(
                      grid: gs.grid,
                      cell: cell,
                      boardLeft: boardLeft,
                      boardTop: boardTop,
                      shake: _shake,
                      particles: particles,
                      popups: popups,
                      hoverCol: hoverCol,
                      previewTier: gs.currentTier,
                      previewRainbow: gs.currentRainbow,
                      showGhost: phase == Phase.playing && aiming,
                      repaint: _ctrl,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),

              // HUD.
              if (phase != Phase.menu) _buildHud(size),

              // Combo flash.
              if (_comboFlash > 0) _buildComboFlash(),

              // Overlays.
              if (phase == Phase.menu) _MenuOverlay(onPlay: _startGame),
              if (phase == Phase.gameOver)
                _GameOverOverlay(
                  score: gs.score,
                  best: gs.best,
                  highestTier: gs.highestTierReached,
                  peakCombo: _peakCombo,
                  onPlay: _startGame,
                ),
            ],
          );
        },
      ),
    );
  }

  void _computeLayout(double w, double h) {
    const topPad = 108.0;
    const bottomPad = 28.0;
    const sidePad = 12.0;
    final maxW = w - sidePad * 2;
    final maxH = h - topPad - bottomPad;
    cell = math.min(maxW / kCols, maxH / kRows);
    final boardW = cell * kCols;
    final boardH = cell * kRows;
    boardLeft = (w - boardW) / 2;
    boardTop = topPad + (maxH - boardH) / 2;
  }

  Widget _buildHud(Size size) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _scoreBlock(),
              const SizedBox(width: 14),
              _statBlock('BEST', '${gs.best}', const Color(0xFFFACC15)),
              const Spacer(),
              _queuePreview(),
              const SizedBox(width: 6),
              _soundButton(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statBlock(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: color.withOpacity(0.8),
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w900,
            shadows: [Shadow(color: color, blurRadius: 12)],
          ),
        ),
      ],
    );
  }

  Widget _scoreBlock() {
    const color = Color(0xFF22D3EE);
    final pulse = Curves.easeOut.transform(_scorePulse.clamp(0.0, 1.0));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'SCORE',
          style: TextStyle(
            color: color.withOpacity(0.8),
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
          ),
        ),
        Transform.scale(
          alignment: Alignment.centerLeft,
          scale: 1.0 + 0.12 * pulse,
          child: Text(
            '${_shownScore.round()}',
            style: TextStyle(
              color: Color.lerp(Colors.white, const Color(0xFFFACC15), pulse),
              fontSize: 26,
              fontWeight: FontWeight.w900,
              shadows: [Shadow(color: color, blurRadius: 12 + 14 * pulse)],
            ),
          ),
        ),
      ],
    );
  }

  Widget _queuePreview() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          'JETZT · NEXT',
          style: TextStyle(
            color: Colors.white.withOpacity(0.6),
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // The block that drops NOW — larger, emphasised.
            _QueueBlock(
              tier: gs.currentTier,
              rainbow: gs.currentRainbow,
              size: 46,
              emphasize: true,
            ),
            const SizedBox(width: 8),
            // The one queued after it — smaller.
            _QueueBlock(
              tier: gs.nextTier,
              rainbow: gs.nextRainbow,
              size: 34,
              emphasize: false,
            ),
          ],
        ),
      ],
    );
  }

  Widget _soundButton() {
    return GestureDetector(
      onTap: () => setState(() => sound.toggle()),
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.only(top: 14, left: 2),
        child: Icon(
          sound.enabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
          color: Colors.white.withOpacity(0.55),
          size: 22,
        ),
      ),
    );
  }

  Widget _buildComboFlash() {
    final t = Curves.easeOut.transform(_comboFlash.clamp(0.0, 1.0));
    return IgnorePointer(
      child: Center(
        child: Transform.scale(
          scale: 1.4 - 0.4 * t,
          child: Opacity(
            opacity: t,
            child: Text(
              _comboFlashText,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 44,
                fontWeight: FontWeight.w900,
                letterSpacing: 2,
                shadows: [
                  Shadow(color: Color(0xFFF472B6), blurRadius: 24),
                  Shadow(color: Color(0xFF22D3EE), blurRadius: 40),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---- Static decorative widgets --------------------------------------------

class _BackgroundGlow extends StatelessWidget {
  const _BackgroundGlow();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.5),
          radius: 1.2,
          colors: [Color(0xFF13203A), Color(0xFF05070D)],
        ),
      ),
      child: SizedBox.expand(),
    );
  }
}

class _MenuOverlay extends StatelessWidget {
  final VoidCallback onPlay;
  const _MenuOverlay({required this.onPlay});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xCC05070D),
      child: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const _Logo(),
              const SizedBox(height: 14),
              Text(
                'Drop · Merge · Chain',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.7),
                  fontSize: 16,
                  letterSpacing: 3,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 40),
              _howToRow('Tippe eine Spalte, um den Block fallen zu lassen'),
              _howToRow('3+ gleiche Farben verschmelzen zur nächsten Stufe'),
              _howToRow('Löse Ketten-Combos aus für Mega-Punkte'),
              _howToRow('Erreiche die goldene Stufe 8 ★'),
              const SizedBox(height: 40),
              _PlayButton(label: 'SPIELEN', onTap: onPlay),
            ],
          ),
        ),
      ),
    );
  }

  Widget _howToRow(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 32),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.bolt, color: Color(0xFFFACC15), size: 18),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                color: Colors.white.withOpacity(0.85),
                fontSize: 14.5,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GameOverOverlay extends StatelessWidget {
  final int score;
  final int best;
  final int highestTier;
  final int peakCombo;
  final VoidCallback onPlay;

  const _GameOverOverlay({
    required this.score,
    required this.best,
    required this.highestTier,
    required this.peakCombo,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    final isBest = score >= best && score > 0;
    return Container(
      color: const Color(0xDD05070D),
      child: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isBest)
                const Text(
                  '🏆 NEUER REKORD!',
                  style: TextStyle(
                    color: Color(0xFFFACC15),
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1,
                  ),
                )
              else
                Text(
                  'GAME OVER',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.85),
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2,
                  ),
                ),
              const SizedBox(height: 18),
              Text(
                '$score',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 68,
                  fontWeight: FontWeight.w900,
                  shadows: [Shadow(color: Color(0xFF22D3EE), blurRadius: 24)],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Best: $best',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.6),
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 22),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _miniStat('Höchste Stufe', '$highestTier'),
                  const SizedBox(width: 28),
                  _miniStat('Beste Combo', 'x$peakCombo'),
                ],
              ),
              const SizedBox(height: 34),
              _PlayButton(label: 'NOCHMAL', onTap: onPlay),
              const SizedBox(height: 16),
              Text(
                'Teile deinen Score & fordere Freunde heraus!',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.5),
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniStat(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 24,
            fontWeight: FontWeight.w900,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withOpacity(0.55),
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (rect) => const LinearGradient(
        colors: [Color(0xFF22D3EE), Color(0xFFF472B6), Color(0xFFFACC15)],
      ).createShader(rect),
      child: const Text(
        'CHAINDROP',
        style: TextStyle(
          color: Colors.white,
          fontSize: 46,
          fontWeight: FontWeight.w900,
          letterSpacing: 3,
        ),
      ),
    );
  }
}

class _PlayButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _PlayButton({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 54, vertical: 18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF22D3EE), Color(0xFF3B82F6)],
          ),
          borderRadius: BorderRadius.circular(40),
          boxShadow: const [
            BoxShadow(color: Color(0x8822D3EE), blurRadius: 28, spreadRadius: 2),
          ],
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.w900,
            letterSpacing: 2,
          ),
        ),
      ),
    );
  }
}

/// A queued block in the HUD. Idles with a gentle breathing glow, and when its
/// value changes the new block drops in from above with a soft bounce and a
/// quick shine — clean and premium, no slot-machine flicker.
class _QueueBlock extends StatefulWidget {
  final int tier;
  final bool rainbow;
  final double size;
  final bool emphasize;

  const _QueueBlock({
    required this.tier,
    required this.rainbow,
    required this.size,
    required this.emphasize,
  });

  @override
  State<_QueueBlock> createState() => _QueueBlockState();
}

class _QueueBlockState extends State<_QueueBlock>
    with TickerProviderStateMixin {
  // One-shot "new block drops in" transition.
  late final AnimationController _enter;
  // Slow continuous breathing glow.
  late final AnimationController _idle;

  @override
  void initState() {
    super.initState();
    _enter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    )..addListener(_repaint);
    _idle = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..addListener(_repaint);
    _idle.repeat(reverse: true);
    _enter.value = 1.0; // start settled
  }

  void _repaint() => setState(() {});

  @override
  void didUpdateWidget(covariant _QueueBlock old) {
    super.didUpdateWidget(old);
    if (widget.tier != old.tier || widget.rainbow != old.rainbow) {
      _enter.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    _idle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final color = widget.rainbow ? Colors.white : Color(kTierColors[widget.tier]);

    // Enter transition: drop in from above with an easeOutBack bounce.
    final e = Curves.easeOutBack.transform(_enter.value.clamp(0.0, 1.0));
    final dropY = (1 - e) * -s * 0.55;
    final scale = 0.72 + 0.28 * e;
    // Bright shine that flashes across the block as it lands, then fades.
    final shine = (1 - _enter.value).clamp(0.0, 1.0);

    // Idle breathing: subtle glow + scale pulse (a touch stronger when emphasised).
    final breath = math.sin(_idle.value * math.pi * 2) * 0.5 + 0.5; // 0..1
    final baseGlow = widget.emphasize ? 0.5 : 0.32;
    final glow = baseGlow + 0.22 * breath * (widget.emphasize ? 1.0 : 0.6);
    final idleScale = 1.0 + (widget.emphasize ? 0.03 : 0.015) * breath;

    return Transform.translate(
      offset: Offset(0, dropY),
      child: Transform.scale(
        scale: scale * idleScale,
        child: Container(
          width: s,
          height: s,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(color, Colors.white, 0.35)!,
                color,
                Color.lerp(color, Colors.black, 0.28)!,
              ],
            ),
            borderRadius: BorderRadius.circular(s * 0.24),
            border: widget.emphasize
                ? Border.all(color: Colors.white.withOpacity(0.5), width: 1.5)
                : null,
            boxShadow: [
              BoxShadow(
                color: color.withOpacity(glow.clamp(0.0, 1.0)),
                blurRadius: (widget.emphasize ? 16 : 11) + 8 * breath,
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Text(
                widget.rainbow ? '★' : '${widget.tier}',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: s * 0.44,
                  shadows: const [Shadow(color: Colors.black38, blurRadius: 3)],
                ),
              ),
              // Landing shine overlay.
              if (shine > 0.01)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(s * 0.24),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Colors.white.withOpacity(0.7 * shine),
                          Colors.white.withOpacity(0.0),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
