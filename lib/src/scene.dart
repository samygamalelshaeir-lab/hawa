import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui';
import 'package:flutter/rendering.dart';
import 'game.dart';
import 'pose.dart';

import 'engine.dart';
import 'gesture.dart';

class ScenePainter extends CustomPainter {
  ScenePainter(this.e, this.phase) : super(repaint: e.revision);
  final AREngine e;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect full = Offset.zero & size;

    if (e.cutout && e.maskImage != null) {
      canvas.saveLayer(full, Paint());
      canvas.drawRect(full, Paint()..color = const Color(0xCC05060A));
      canvas.drawImageRect(
        e.maskImage!,
        Rect.fromLTWH(0, 0, e.maskImage!.width.toDouble(), e.maskImage!.height.toDouble()),
        full,
        Paint()..blendMode = BlendMode.dstOut,
      );
      canvas.restore();
    }

    for (final Stroke s in e.strokes) {
      _stroke(canvas, s.pts, s.color, s.width);
    }

    if (e.mode == AppMode.write) {
      for (final List<Offset> s in e.ink) {
        _stroke(canvas, s, const Color(0xFFFFFFFF), 3.5);
      }
      if (e.currentInk.length > 1) {
        _stroke(canvas, e.currentInk, const Color(0xFFFFE082), 4.5);
      }
    }

    if (e.portal && e.g.hasHand && e.g.palmPolygon.length > 3) {
      _portal(canvas, size);
    }

    if (e.mode == AppMode.body) {
      PosePainter.paint(canvas, size, e.pose, phase: phase);
      final PostureNote? n = e.note;
      if (n != null) {
        final TextPainter tp = TextPainter(
          textDirection: TextDirection.rtl,
          text: TextSpan(
              text: n.text,
              style: const TextStyle(color: Color(0xFFFFE082), fontSize: 13, height: 1.5)),
        )..layout(maxWidth: size.width - 60);
        final Rect box = Rect.fromLTWH(
            30, size.height - tp.height - 110, tp.width + 24, tp.height + 20);
        canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(12)),
            Paint()..color = const Color(0xE60A0F16));
        tp.paint(canvas, Offset(box.left + 12, box.top + 10));
      }
      return;
    }

    if (e.mode == AppMode.game) {
      _game(canvas, size);
    }

    if (e.g.hasHand) {
      final Offset c = Offset(e.g.cursor.dx * size.width, e.g.cursor.dy * size.height);
      final Color cc = e.g.pinching ? e.color : const Color(0xFFFFFFFF);
      canvas.drawCircle(c, 16, Paint()..color = cc.withValues(alpha: 0.18));
      canvas.drawCircle(c, 7, Paint()..color = cc.withValues(alpha: 0.9));
    }

    if (e.mode == AppMode.draw) _palette(canvas, size);
  }

  void _stroke(Canvas canvas, List<Offset> pts, Color color, double w) {
    if (pts.length < 2) return;
    final Path p = Path();
    p.moveTo(pts[0].dx * 1e9, pts[0].dy * 1e9);
    for (int i = 1; i < pts.length; i++) {
      p.lineTo(pts[i].dx * 1e9, pts[i].dy * 1e9);
    }
    canvas.save();
    canvas.scale(1e-9);
    canvas.drawPath(
        p,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 1e9
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);
    canvas.restore();
  }

  void _portal(Canvas canvas, Size size) {
    final Path poly = Path();
    final List<Offset> pts = e.g.palmPolygon;
    poly.moveTo(pts.first.dx * size.width, pts.first.dy * size.height);
    for (final Offset p in pts.skip(1)) {
      poly.lineTo(p.dx * size.width, p.dy * size.height);
    }
    poly.close();
    canvas.save();
    canvas.clipPath(poly);
    final Offset c = Offset(e.g.palm.dx * size.width, e.g.palm.dy * size.height);
    final double r = e.g.handScale * size.width * 1.6;
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = ui.Gradient.radial(c, r, <Color>[
            const Color(0xFF7B2FF7),
            const Color(0xFF2F80ED),
            const Color(0x00000000)
          ], <double>[0.0, 0.55, 1.0]));
    for (int i = 0; i < 5; i++) {
      final double a = phase * (1.2 + i * 0.35) + i;
      final Path arc = Path();
      arc.addArc(
          Rect.fromCircle(center: c, radius: r * (0.25 + i * 0.14)),
          a,
          2.2);
      canvas.drawPath(
          arc,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = Color.lerp(const Color(0xFF9BF6FF), const Color(0xFFFFC6FF), (i / 4))!
                .withValues(alpha: 0.75));
    }
    canvas.restore();
  }

  void _game(Canvas canvas, Size size) {
    const List<Color> cols = <Color>[
      Color(0xFFFF5C5C),
      Color(0xFFFFB03A),
      Color(0xFF6BCB77),
      Color(0xFF4D96FF)
    ];
    for (final Fruit f in e.game.fruits) {
      final Offset c = Offset(f.pos.dx * size.width, f.pos.dy * size.height);
      canvas.drawCircle(c, f.r * size.width, Paint()..color = cols[f.kind]);
      canvas.drawCircle(
          c.translate(-f.r * size.width * 0.3, -f.r * size.width * 0.3),
          f.r * size.width * 0.28,
          Paint()..color = const Color(0x55FFFFFF));
    }
    for (final Slice s in e.game.slices) {
      final double a = (18 - s.age) / 18;
      canvas.drawCircle(Offset(s.pts.first.dx * size.width, s.pts.first.dy * size.height),
          10 + (18 - s.age) * 3.0, Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: a * 0.6));
    }
    final TextPainter tp = TextPainter(
      textDirection: TextDirection.rtl,
      text: TextSpan(
          text: '${e.game.score}',
          style: const TextStyle(color: Colors0.white, fontSize: 44, fontWeight: FontWeight.w800)),
    )..layout();
    tp.paint(canvas, Offset(size.width - tp.width - 28, 24));
  }

  void _palette(Canvas canvas, Size size) {
    final double y = size.height - 54;
    for (int i = 0; i < palette.length; i++) {
      final double x = 26.0 + i * 52;
      final bool on = e.color == palette[i];
      canvas.drawCircle(Offset(x, y), on ? 19 : 15,
          Paint()..color = palette[i].withValues(alpha: on ? 1 : 0.75));
      if (on) {
        canvas.drawCircle(
            Offset(x, y),
            23,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = const Color(0xFFFFFFFF));
      }
      final TextPainter tp = TextPainter(
        textDirection: TextDirection.rtl,
        text: TextSpan(
            text: '${i + 1}',
            style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 12)),
      )..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, y + 24));
    }
  }

  @override
  bool shouldRepaint(covariant ScenePainter old) => true;
}

class Colors0 {
  static const Color white = Color(0xFFFFFFFF);
}
