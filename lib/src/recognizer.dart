import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

class Template {
  final String text;
  final List<List<Offset>> strokes;
  const Template(this.text, this.strokes);
}

class Recognition {
  final String text;
  final double score;
  const Recognition(this.text, this.score);
}

/// Offline stroke recogniser.
///
/// Strokes are normalised to a unit box, resampled by arc length, and compared
/// to every template with dynamic time warping in both directions. No network
/// and no model file: templates are plain point lists, so a word learned on the
/// phone is one more template.
class Recognizer {
  final List<Template> templates;
  Recognizer(this.templates);

  static const int resample = 32;

  static Recognizer fromJson(String raw) {
    final dynamic data = jsonDecode(raw);
    final List<Template> out = <Template>[];
    for (final dynamic w in (data['words'] as List<dynamic>)) {
      final List<List<Offset>> strokes = <List<Offset>>[];
      for (final dynamic s in (w['s'] as List<dynamic>)) {
        strokes.add(<Offset>[
          for (final dynamic p in (s as List<dynamic>))
            Offset((p[0] as num).toDouble(), (p[1] as num).toDouble())
        ]);
      }
      out.add(Template(w['t'] as String, strokes));
    }
    return Recognizer(out);
  }

  List<List<Offset>> _normalize(List<List<Offset>> strokes) {
    double minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9;
    for (final List<Offset> s in strokes) {
      for (final Offset p in s) {
        minX = math.min(minX, p.dx);
        minY = math.min(minY, p.dy);
        maxX = math.max(maxX, p.dx);
        maxY = math.max(maxY, p.dy);
      }
    }
    final double w = math.max(maxX - minX, 1e-4);
    final double h = math.max(maxY - minY, 1e-4);
    final double sx = 1.0 / w;
    final double sy = 1.0 / h;
    final List<List<Offset>> out = <List<Offset>>[];
    for (final List<Offset> s in strokes) {
      if (s.length < 2) continue;
      final List<Offset> r = <Offset>[];
      for (int i = 0; i < resample; i++) {
        final double t = i / (resample - 1);
        final double pos = t * (s.length - 1);
        final int i0 = pos.floor().clamp(0, s.length - 1);
        final int i1 = (i0 + 1).clamp(0, s.length - 1);
        final double f = pos - i0;
        r.add(Offset(
            (s[i0].dx + (s[i1].dx - s[i0].dx) * f - minX) * sx,
            (s[i0].dy + (s[i1].dy - s[i0].dy) * f - minY) * sy));
      }
      out.add(r);
    }
    return out;
  }

  List<List<double>> _features(List<Offset> pts) {
    final List<List<double>> f = <List<double>>[];
    for (int i = 0; i < pts.length; i++) {
      final Offset a = pts[i == 0 ? 0 : i - 1];
      final Offset b = pts[i == pts.length - 1 ? i : i + 1];
      final Offset t = b - a;
      final double len = t.distance == 0 ? 1 : t.distance;
      f.add(<double>[pts[i].dx, pts[i].dy, t.dx / len, t.dy / len]);
    }
    return f;
  }

  double _dtwF(List<List<double>> a, List<List<double>> b) {
    final int n = a.length, m = b.length;
    final List<double> prev = List<double>.filled(m + 1, double.infinity);
    final List<double> cur = List<double>.filled(m + 1, double.infinity);
    prev[0] = 0;
    for (int i = 1; i <= n; i++) {
      cur[0] = double.infinity;
      for (int j = 1; j <= m; j++) {
        final double dx = a[i - 1][0] - b[j - 1][0];
        final double dy = a[i - 1][1] - b[j - 1][1];
        final double tx = a[i - 1][2] - b[j - 1][2];
        final double ty = a[i - 1][3] - b[j - 1][3];
        final double d = math.sqrt(dx * dx + dy * dy + 0.05 * (tx * tx + ty * ty));
        final double best = math.min(math.min(prev[j], cur[j - 1]), prev[j - 1]);
        cur[j] = d + (best.isInfinite ? 0 : best);
      }
      for (int j = 0; j <= m; j++) {
        prev[j] = cur[j];
      }
    }
    return prev[m] / (n + m);
  }

  double _dtw(List<Offset> a, List<Offset> b) {
    if (a.length < 2 || b.length < 2) return double.infinity;
    return math.min(_dtwF(_features(a), _features(b)),
        _dtwF(_features(a), _features(b.reversed.toList())));
  }

  double _distance(List<List<Offset>> a, List<List<Offset>> b) {
    if (a.isEmpty || b.isEmpty) return double.infinity;
    if (a.length == b.length) {
      double sum = 0;
      for (int i = 0; i < a.length; i++) {
        sum += _dtw(a[i], b[i]);
      }
      return sum / a.length;
    }
    final List<Offset> ca = <Offset>[for (final List<Offset> s in a) ...s];
    final List<Offset> cb = <Offset>[for (final List<Offset> s in b) ...s];
    return _dtw(ca, cb);
  }

  Recognition? recognize(List<List<Offset>> strokes, {double maxScore = 0.16}) {
    final List<List<Offset>> norm = _normalize(strokes);
    if (norm.isEmpty) return null;
    Recognition? best;
    for (final Template t in templates) {
      final List<List<Offset>> tn = _normalize(t.strokes);
      if (tn.isEmpty) continue;
      final double d = _distance(norm, tn);
      if (best == null || d < best.score) best = Recognition(t.text, d);
    }
    if (best == null) return null;
    return best.score <= maxScore ? best : null;
  }
}
