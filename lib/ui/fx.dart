import 'dart:math' as math;
import 'dart:ui';

/// A tiny glowing particle thrown when blocks merge.
class Particle {
  Offset pos; // in board-local pixels
  Offset vel;
  double life; // seconds remaining
  final double maxLife;
  final double size;
  final Color color;

  Particle({
    required this.pos,
    required this.vel,
    required this.life,
    required this.size,
    required this.color,
  }) : maxLife = life;

  bool get dead => life <= 0;

  void update(double dt) {
    pos += vel * dt;
    vel = Offset(vel.dx * 0.90, vel.dy + 640 * dt); // drag + gravity
    life -= dt;
  }

  double get t => (life / maxLife).clamp(0.0, 1.0);
}

/// Floating "+120" / "COMBO x3" text that rises and fades after a merge.
class ScorePopup {
  Offset pos;
  double life;
  final double maxLife;
  final String text;
  final Color color;
  final double scale;

  ScorePopup({
    required this.pos,
    required this.text,
    required this.color,
    this.life = 0.9,
    this.scale = 1.0,
  }) : maxLife = 0.9;

  bool get dead => life <= 0;

  void update(double dt) {
    pos += const Offset(0, -46) * dt;
    life -= dt;
  }

  double get t => (life / maxLife).clamp(0.0, 1.0);
}

/// Spawns a burst of particles at a point.
List<Particle> burst(Offset at, Color color, int count, math.Random rng) {
  final out = <Particle>[];
  for (int i = 0; i < count; i++) {
    final a = rng.nextDouble() * math.pi * 2;
    final speed = 60 + rng.nextDouble() * 220;
    out.add(Particle(
      pos: at,
      vel: Offset(math.cos(a), math.sin(a)) * speed,
      life: 0.35 + rng.nextDouble() * 0.45,
      size: 2.5 + rng.nextDouble() * 4.5,
      color: color,
    ));
  }
  return out;
}
