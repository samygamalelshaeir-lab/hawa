import 'dart:math' as math;
import 'dart:ui';
import 'recognizer.dart';

List<Offset> _line(List<Offset> ctrl, int n) {
  // Catmull-Rom through control points.
  final List<Offset> out = <Offset>[];
  for (int i = 0; i < ctrl.length - 1; i++) {
    final Offset p0 = ctrl[i == 0 ? 0 : i - 1];
    final Offset p1 = ctrl[i];
    final Offset p2 = ctrl[i + 1];
    final Offset p3 = ctrl[i + 2 < ctrl.length ? i + 2 : ctrl.length - 1];
    for (int s = 0; s < n; s++) {
      final double t = s / n;
      final double t2 = t * t, t3 = t2 * t;
      out.add(Offset(
        0.5 * ((2 * p1.dx) + (-p0.dx + p2.dx) * t + (2 * p0.dx - 5 * p1.dx + 4 * p2.dx - p3.dx) * t2 + (-p0.dx + 3 * p1.dx - 3 * p2.dx + p3.dx) * t3),
        0.5 * ((2 * p1.dy) + (-p0.dy + p2.dy) * t + (2 * p0.dy - 5 * p1.dy + 4 * p2.dy - p3.dy) * t2 + (-p0.dy + 3 * p1.dy - 3 * p2.dy + p3.dy) * t3),
      ));
    }
  }
  out.add(ctrl.last);
  return out;
}

List<Offset> _circle(Offset c, double r, int n) => <Offset>[
      for (int i = 0; i <= n; i++)
        Offset(c.dx + r * math.cos(i / n * 2 * math.pi),
            c.dy + r * math.sin(i / n * 2 * math.pi))
    ];

/// Built-in single-stroke templates: Latin and Arabic-Indic digits.
/// Anything else is added by writing it once and naming it (teach mode).
List<Template> builtinTemplates() {
  final List<Template> t = <Template>[];
  void add(String label, List<Offset> path) =>
      t.add(Template(label, <List<Offset>>[path]));

  for (int d = 0; d <= 9; d++) {
    switch (d) {
      case 0:
        add('0', _circle(const Offset(0.5, 0.5), 0.4, 40));
        add('٠', _circle(const Offset(0.5, 0.5), 0.3, 40));
        break;
      case 1:
        add('1', _line(<Offset>[const Offset(0.35, 0.2), const Offset(0.5, 0.12), const Offset(0.5, 0.88)], 20));
        add('١', _line(<Offset>[const Offset(0.5, 0.15), const Offset(0.5, 0.85)], 20));
        break;
      case 2:
        add('2', _line(<Offset>[const Offset(0.2, 0.3), const Offset(0.45, 0.1), const Offset(0.75, 0.3), const Offset(0.25, 0.85), const Offset(0.8, 0.85)], 20));
        add('٢', _line(<Offset>[const Offset(0.75, 0.2), const Offset(0.4, 0.2), const Offset(0.3, 0.5), const Offset(0.7, 0.55), const Offset(0.55, 0.85), const Offset(0.2, 0.8)], 20));
        break;
      case 3:
        add('3', _line(<Offset>[const Offset(0.2, 0.15), const Offset(0.7, 0.2), const Offset(0.45, 0.5), const Offset(0.8, 0.6), const Offset(0.5, 0.9), const Offset(0.18, 0.82)], 20));
        add('٣', _line(<Offset>[const Offset(0.25, 0.15), const Offset(0.75, 0.15), const Offset(0.45, 0.45), const Offset(0.8, 0.6), const Offset(0.5, 0.88), const Offset(0.2, 0.8)], 20));
        break;
      case 4:
        add('4', _line(<Offset>[const Offset(0.6, 0.1), const Offset(0.2, 0.6), const Offset(0.85, 0.6), const Offset(0.6, 0.1), const Offset(0.6, 0.9)], 20));
        add('٤', _line(<Offset>[const Offset(0.3, 0.2), const Offset(0.7, 0.25), const Offset(0.45, 0.6), const Offset(0.8, 0.62), const Offset(0.45, 0.85), const Offset(0.25, 0.7)], 20));
        break;
      case 5:
        add('5', _line(<Offset>[const Offset(0.75, 0.12), const Offset(0.3, 0.14), const Offset(0.3, 0.45), const Offset(0.7, 0.55), const Offset(0.6, 0.9), const Offset(0.2, 0.82)], 20));
        add('٥', _circle(const Offset(0.5, 0.5), 0.3, 40));
        break;
      case 6:
        add('6', _line(<Offset>[const Offset(0.7, 0.1), const Offset(0.35, 0.45), const Offset(0.3, 0.75), const Offset(0.55, 0.9), const Offset(0.75, 0.72), const Offset(0.6, 0.55), const Offset(0.3, 0.62)], 20));
        add('٦', _line(<Offset>[const Offset(0.3, 0.2), const Offset(0.75, 0.35), const Offset(0.3, 0.85)], 20));
        break;
      case 7:
        add('7', _line(<Offset>[const Offset(0.2, 0.15), const Offset(0.8, 0.15), const Offset(0.4, 0.9)], 20));
        add('٧', _line(<Offset>[const Offset(0.2, 0.25), const Offset(0.5, 0.8), const Offset(0.8, 0.25)], 20));
        break;
      case 8:
        add('8', _line(<Offset>[const Offset(0.5, 0.5), const Offset(0.3, 0.3), const Offset(0.5, 0.12), const Offset(0.7, 0.3), const Offset(0.5, 0.5), const Offset(0.28, 0.7), const Offset(0.5, 0.9), const Offset(0.72, 0.7), const Offset(0.5, 0.5)], 20));
        add('٨', _line(<Offset>[const Offset(0.2, 0.2), const Offset(0.5, 0.8), const Offset(0.8, 0.2)], 20));
        break;
      case 9:
        add('9', _line(<Offset>[const Offset(0.72, 0.35), const Offset(0.5, 0.12), const Offset(0.3, 0.32), const Offset(0.5, 0.52), const Offset(0.72, 0.35), const Offset(0.6, 0.9)], 20));
        add('٩', _line(<Offset>[const Offset(0.3, 0.15), const Offset(0.7, 0.15), const Offset(0.35, 0.85)], 20));
        break;
    }
  }
  return t;
}
