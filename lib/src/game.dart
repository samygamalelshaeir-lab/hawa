import 'dart:math' as math;
import 'dart:ui';

class Fruit {
  Offset pos;
  Offset vel;
  double r;
  final int kind;
  double rot;
  bool dead = false;
  Fruit(this.pos, this.vel, this.r, this.kind) : rot = 0;
}

class Slice {
  final List<Offset> pts = <Offset>[];
  int age = 0;
}

/// Fruit-slicer played with the fingertip. Nothing but the hand.
class SlicerGame {
  final math.Random rnd = math.Random();
  final List<Fruit> fruits = <Fruit>[];
  final List<Slice> slices = <Slice>[];
  int score = 0;
  int lives = 3;
  bool over = false;
  double spawn = 0;
  double t = 0;

  void reset() {
    fruits.clear();
    slices.clear();
    score = 0;
    lives = 3;
    over = false;
    spawn = 0;
    t = 0;
  }

  void update(double dt, Offset? tip) {
    if (over) return;
    t += dt;
    spawn -= dt;
    if (spawn <= 0) {
      spawn = math.max(0.35, 0.9 - t * 0.01);
      final double x = 0.15 + rnd.nextDouble() * 0.7;
      fruits.add(Fruit(
          Offset(x, 1.05),
          Offset((rnd.nextDouble() - 0.5) * 0.25, -1.05 - rnd.nextDouble() * 0.25),
          0.055 + rnd.nextDouble() * 0.02,
          rnd.nextInt(4)));
    }
    for (final Fruit f in fruits) {
      f.vel = Offset(f.vel.dx, f.vel.dy + 1.35 * dt);
      f.pos = f.pos + f.vel * dt;
      f.rot += dt * 2.2;
      if (f.pos.dy > 1.15 && f.vel.dy > 0) {
        f.dead = true;
        lives -= 1;
        if (lives <= 0) over = true;
      }
    }
    if (tip != null) {
      for (final Fruit f in fruits) {
        if (f.dead) continue;
        if ((f.pos - tip).distance < f.r * 1.35) {
          f.dead = true;
          score += 1;
          slices.add(Slice()..pts.add(f.pos));
        }
      }
    }
    fruits.removeWhere((Fruit f) => f.dead);
    for (final Slice s in slices) {
      s.age += 1;
    }
    slices.removeWhere((Slice s) => s.age > 18);
  }
}
