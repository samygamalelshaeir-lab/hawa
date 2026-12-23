import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';
import 'models.dart';

/// 2D affine: p' = (a*x + b*y + tx, c*x + d*y + ty)
class Affine2 {
  final double a, b, c, d, tx, ty;
  const Affine2(this.a, this.b, this.c, this.d, this.tx, this.ty);
  static const Affine2 identity = Affine2(1, 0, 0, 1, 0, 0);
  Offset apply(Offset p) =>
      Offset(a * p.dx + b * p.dy + tx, c * p.dx + d * p.dy + ty);
}

/// Camera motion between two grey frames, estimated without ARCore.
///
/// Corners in the previous frame are matched to the current frame by brute
/// force: a small patch around each corner is compared at every offset in a
/// search window and the best match wins, but only if it is clearly better than
/// the runner-up. Deterministic, cheap at 160x120, and easy to hold to a test.
/// The surviving pairs are fitted with RANSAC to a similarity (pan, roll and a
/// little zoom), which is then applied to the strokes.
class MotionEstimator {
  final int maxCorners;
  final int radius;
  final int half;
  int lastCorners = 0;
  int lastMatched = 0;
  int lastInliers = 0;
  double lastMedianDx = 0;
  double lastMedianDy = 0;

  MotionEstimator({this.maxCorners = 120, this.radius = 12, this.half = 3});

  Offset? _match(GrayFrame prev, GrayFrame cur, double px, double py) {
    final int w = prev.w, h = prev.h;
    final int pxr = px.round(), pyr = py.round();
    if (pxr < half + 1 || pyr < half + 1 || pxr >= w - half - 1 || pyr >= h - half - 1) {
      return null;
    }
    double best = double.infinity, second = double.infinity;
    int bx = 0, by = 0;
    final int span = 2 * half + 1;
    for (int dy = -radius; dy <= radius; dy++) {
      final int cy = pyr + dy;
      if (cy < half || cy >= h - half) continue;
      for (int dx = -radius; dx <= radius; dx++) {
        final int cx = pxr + dx;
        if (cx < half || cx >= w - half) continue;
        double sad = 0;
        for (int oy = -half; oy <= half; oy++) {
          final int i0 = (pyr + oy) * w + pxr - half;
          final int i1 = (cy + oy) * w + cx - half;
          for (int ox = 0; ox < span; ox++) {
            sad += (prev.data[i0 + ox] - cur.data[i1 + ox]).abs();
          }
        }
        if (sad < best) {
          second = best;
          best = sad;
          bx = dx;
          by = dy;
        } else if (sad < second) {
          second = sad;
        }
      }
    }
    if (best > 1400) return null; // flat or occluded
    if (second < best * 1.02) return null; // ambiguous, two places look alike
    return Offset(pxr + bx.toDouble(), pyr + by.toDouble());
  }

  List<Offset> _corners(GrayFrame f) {
    final int w = f.w, h = f.h;
    final List<double> resp = List<double>.filled(w * h, 0);
    for (int y = 1; y < h - 1; y++) {
      for (int x = 1; x < w - 1; x++) {
        final int i = y * w + x;
        final double ix = (f.data[i + 1] - f.data[i - 1]) / 2;
        final double iy = (f.data[i + w] - f.data[i - w]) / 2;
        resp[i] = ix * ix + iy * iy;
      }
    }
    final List<int> idx = List<int>.generate(w * h, (int i) => i)
      ..sort((int a, int b) => resp[b].compareTo(resp[a]));
    final List<Offset> out = <Offset>[];
    for (final int i in idx) {
      if (resp[i] < 20) break;
      final double x = (i % w).toDouble(), y = (i ~/ w).toDouble();
      if (x < 6 || y < 6 || x > w - 7 || y > h - 7) continue;
      bool ok = true;
      for (final Offset o in out) {
        if ((o - Offset(x, y)).distance < 7) {
          ok = false;
          break;
        }
      }
      if (!ok) continue;
      out.add(Offset(x, y));
      if (out.length >= maxCorners) break;
    }
    return out;
  }

  Affine2? _similarityFrom(List<Offset> p, List<Offset> q) {
    final int n = p.length;
    if (n < 2) return null;
    double mpx = 0, mpy = 0, mqx = 0, mqy = 0;
    for (int i = 0; i < n; i++) {
      mpx += p[i].dx;
      mpy += p[i].dy;
      mqx += q[i].dx;
      mqy += q[i].dy;
    }
    mpx /= n;
    mpy /= n;
    mqx /= n;
    mqy /= n;
    double num = 0, den = 0, cross = 0;
    for (int i = 0; i < n; i++) {
      final double px = p[i].dx - mpx, py = p[i].dy - mpy;
      final double qx = q[i].dx - mqx, qy = q[i].dy - mqy;
      num += px * qx + py * qy;
      cross += px * qy - py * qx;
      den += px * px + py * py;
    }
    if (den < 1e-6) return null;
    final double s = math.sqrt(num * num + cross * cross) / den;
    final double th = math.atan2(cross, num);
    final double cs = math.cos(th) * s, sn = math.sin(th) * s;
    return Affine2(cs, -sn, sn, cs, mqx - (cs * mpx - sn * mpy),
        mqy - (sn * mpx + cs * mpy));
  }

  Affine2? estimate(GrayFrame prev, GrayFrame cur) {
    if (prev.w != cur.w || prev.h != cur.h) return null;
    final List<Offset> pts = _corners(prev);
    lastCorners = pts.length;
    if (pts.length < 14) return null;

    final List<Offset> from = <Offset>[];
    final List<Offset> to = <Offset>[];
    for (final Offset p in pts) {
      final Offset? m = _match(prev, cur, p.dx, p.dy);
      if (m == null) continue;
      from.add(p);
      to.add(m);
    }
    lastMatched = from.length;
    if (from.length < 12) return null;

    final List<double> dxs = <double>[for (int i = 0; i < from.length; i++) to[i].dx - from[i].dx]..sort();
    final List<double> dys = <double>[for (int i = 0; i < from.length; i++) to[i].dy - from[i].dy]..sort();
    lastMedianDx = dxs[dxs.length ~/ 2];
    lastMedianDy = dys[dys.length ~/ 2];

    final math.Random rnd = math.Random(11);
    List<int> best = <int>[];
    for (int it = 0; it < 150; it++) {
      final int i = rnd.nextInt(from.length);
      final int j = rnd.nextInt(from.length);
      if (i == j) continue;
      if ((from[i] - from[j]).distance < 10) continue;
      final Affine2? m = _similarityFrom(
          <Offset>[from[i], from[j]], <Offset>[to[i], to[j]]);
      if (m == null) continue;
      final List<int> inl = <int>[];
      for (int k = 0; k < from.length; k++) {
        if ((m.apply(from[k]) - to[k]).distance < 2.0) inl.add(k);
      }
      if (inl.length > best.length) best = inl;
    }
    if (best.length < 10) return null;
    final Affine2? refined = _similarityFrom(
        <Offset>[for (final int i in best) from[i]],
        <Offset>[for (final int i in best) to[i]]);
    if (refined == null) return null;
    lastInliers = best.length;
    final double s = math.sqrt(refined.a * refined.a + refined.c * refined.c);
    if (s < 0.9 || s > 1.1) return null;
    if (refined.tx.abs() > prev.w * 0.25 || refined.ty.abs() > prev.h * 0.25) {
      return null;
    }
    return refined;
  }
}
