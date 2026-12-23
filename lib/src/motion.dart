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
  Offset applyXY(double x, double y) =>
      Offset(a * x + b * y + tx, c * x + d * y + ty);
}

class _Pyr {
  final List<Float32List> levels = <Float32List>[];
  final List<int> ws = <int>[];
  final List<int> hs = <int>[];
}

_Pyr _buildPyr(GrayFrame f, int levels) {
  final _Pyr p = _Pyr();
  int w = f.w, h = f.h;
  Float32List base = Float32List(w * h);
  for (int i = 0; i < w * h; i++) {
    base[i] = f.data[i].toDouble();
  }
  p.levels.add(base);
  p.ws.add(w);
  p.hs.add(h);
  for (int l = 1; l < levels; l++) {
    final int nw = w ~/ 2, nh = h ~/ 2;
    if (nw < 16 || nh < 16) break;
    final Float32List n = Float32List(nw * nh);
    for (int y = 0; y < nh; y++) {
      for (int x = 0; x < nw; x++) {
        final int i0 = (2 * y) * w + 2 * x;
        n[y * nw + x] = (base[i0] +
                base[i0 + 1] +
                base[i0 + w] +
                base[i0 + w + 1]) /
            4.0;
      }
    }
    p.levels.add(n);
    p.ws.add(nw);
    p.hs.add(nh);
    base = n;
    w = nw;
    h = nh;
  }
  return p;
}

double _bilinear(Float32List img, int w, int h, double x, double y) {
  if (x < 0 || y < 0 || x >= w - 1 || y >= h - 1) return 0;
  final int x0 = x.floor(), y0 = y.floor();
  final double fx = x - x0, fy = y - y0;
  final int i = y0 * w + x0;
  final double v00 = img[i], v10 = img[i + 1];
  final double v01 = img[i + w], v11 = img[i + w + 1];
  return v00 * (1 - fx) * (1 - fy) +
      v10 * fx * (1 - fy) +
      v01 * (1 - fx) * fy +
      v11 * fx * fy;
}

/// Pyramidal Lucas-Kanade translation for one point. Returns new position.
Offset? _lk(Float32List prev, Float32List cur, int w, int h, double px, double py) {
  const int half = 3;
  double dx = 0, dy = 0;
  for (int it = 0; it < 12; it++) {
    double gxx = 0, gxy = 0, gyy = 0, bx = 0, by = 0;
    final double cx = px + dx, cy = py + dy;
    if (cx < half + 1 || cy < half + 1 || cx >= w - half - 1 || cy >= h - half - 1) {
      return null;
    }
    for (int oy = -half; oy <= half; oy++) {
      for (int ox = -half; ox <= half; ox++) {
        final double x = cx + ox, y = cy + oy;
        final double ix = (_bilinear(prev, w, h, x + 1, y) -
                _bilinear(prev, w, h, x - 1, y)) /
            2;
        final double iy = (_bilinear(prev, w, h, x, y + 1) -
                _bilinear(prev, w, h, x, y - 1)) /
            2;
        final double dt = _bilinear(cur, w, h, x, y) - _bilinear(prev, w, h, x, y);
        gxx += ix * ix;
        gxy += ix * iy;
        gyy += iy * iy;
        bx += ix * dt;
        by += iy * dt;
      }
    }
    final double det = gxx * gyy - gxy * gxy;
    if (det.abs() < 1e-6) return null;
    final double ndx = (-gyy * bx + gxy * by) / det;
    final double ndy = (gxy * bx - gxx * by) / det;
    if (!ndx.isFinite || !ndy.isFinite) return null;
    dx += ndx;
    dy += ndy;
    if (ndx.abs() + ndy.abs() < 0.02) break;
  }
  return Offset(px + dx, py + dy);
}

List<Offset> _corners(GrayFrame f, int maxPts) {
  final int w = f.w, h = f.h;
  final Float32List g = Float32List(w * h);
  for (int i = 0; i < w * h; i++) {
    g[i] = f.data[i].toDouble();
  }
  final List<double> resp = List<double>.filled(w * h, 0);
  for (int y = 1; y < h - 1; y++) {
    for (int x = 1; x < w - 1; x++) {
      final int i = y * w + x;
      final double ix = (g[i + 1] - g[i - 1]) / 2;
      final double iy = (g[i + w] - g[i - w]) / 2;
      resp[i] = ix * ix + iy * iy;
    }
  }
  final List<int> idx = List<int>.generate(w * h, (int i) => i)
    ..sort((int a, int b) => resp[b].compareTo(resp[a]));
  final List<Offset> out = <Offset>[];
  for (final int i in idx) {
    if (resp[i] < 250) break;
    final double x = (i % w).toDouble(), y = (i ~/ w).toDouble();
    if (x < 6 || y < 6 || x > w - 7 || y > h - 7) continue;
    bool ok = true;
    for (final Offset o in out) {
      if ((o - Offset(x, y)).distance < 6) {
        ok = false;
        break;
      }
    }
    if (!ok) continue;
    out.add(Offset(x, y));
    if (out.length >= maxPts) break;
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
  final double tx = mqx - (cs * mpx - sn * mpy);
  final double ty = mqy - (sn * mpx + cs * mpy);
  return Affine2(cs, -sn, sn, cs, tx, ty);
}

/// Estimates camera motion between two grey frames as a 2D similarity.
///
/// This is the anchoring engine: strokes are stored in the frame they were
/// drawn in and every accepted estimate moves them with the picture, so they
/// stay on the same piece of the room while the phone moves.
class MotionEstimator {
  final int maxCorners;
  final int maxLevels;
  Affine2? _last;
  int lastInliers = 0;
  int lastCorners = 0;

  MotionEstimator({this.maxCorners = 120, this.maxLevels = 3});

  Affine2? get last => _last;

  Affine2? estimate(GrayFrame prev, GrayFrame cur) {
    if (prev.w != cur.w || prev.h != cur.h) return null;
    final List<Offset> pts = _corners(prev, maxCorners);
    lastCorners = pts.length;
    if (pts.length < 14) return null;
    final _Pyr pp = _buildPyr(prev, maxLevels);
    final _Pyr cp = _buildPyr(cur, maxLevels);
    final int top = pp.levels.length - 1;
    final List<Offset> from = <Offset>[];
    final List<Offset> to = <Offset>[];
    for (final Offset p in pts) {
      double x = p.dx, y = p.dy;
      Offset? curPos;
      for (int l = top; l >= 0; l--) {
        final double sc = math.pow(2, l).toDouble();
        final Offset? r = _lk(pp.levels[l], cp.levels[l], pp.ws[l], pp.hs[l],
            x / sc, y / sc);
        if (r == null) break;
        curPos = r * sc;
      }
      if (curPos == null) continue;
      from.add(p);
      to.add(curPos);
    }
    if (from.length < 14) return null;

    // RANSAC over point pairs, then least squares on the inliers.
    final math.Random rnd = math.Random(7);
    List<int> best = <int>[];
    for (int it = 0; it < 70; it++) {
      final int i = rnd.nextInt(from.length);
      final int j = rnd.nextInt(from.length);
      if (i == j) continue;
      if ((from[i] - from[j]).distance < 8) continue;
      final List<int> inl = <int>[];
      final Affine2? m = _similarityFrom(<Offset>[from[i], from[j]],
          <Offset>[to[i], to[j]]);
      if (m == null) continue;
      for (int k = 0; k < from.length; k++) {
        if ((m.apply(from[k]) - to[k]).distance < 1.6) inl.add(k);
      }
      if (inl.length > best.length) best = inl;
    }
    if (best.length < 12) return null;
    final Affine2? refined = _similarityFrom(
        <Offset>[for (final int i in best) from[i]],
        <Offset>[for (final int i in best) to[i]]);
    if (refined == null) return null;
    lastInliers = best.length;
    // Gate wild estimates: this is a handheld camera, not a cut.
    final double s = math.sqrt(refined.a * refined.a + refined.c * refined.c);
    final double tmag = math.sqrt(refined.tx * refined.tx + refined.ty * refined.ty);
    if (s < 0.94 || s > 1.06) return null;
    if (tmag > prev.w * 0.2) return null;
    _last = refined;
    return refined;
  }
}
