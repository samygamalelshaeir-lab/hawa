import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:hawa/src/engine.dart';
import 'package:hawa/src/models.dart';
import 'package:hawa/src/motion.dart';

/// The anchoring proof, run on real camera-like frames.
///
/// Two frames are cut from the same photo at different offsets, which is what a
/// hand-held camera does when it pans. The estimator sees only the grey frames.
/// A stroke drawn in the first frame must end up on the same piece of the
/// picture in the second one.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('camera motion is recovered and the stroke stays on the scene', () async {
    final Uint8List bytes = File('assets/woman_hands.jpg').readAsBytesSync();
    final ui.Codec codec = await ui.instantiateImageCodec(bytes);
    final ui.Image img = (await codec.getNextFrame()).image;
    final ByteData? raw = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    expect(raw, isNotNull);
    final Uint8List rgba = raw!.buffer.asUint8List();
    final int iw = img.width, ih = img.height;

    const int cw = 400, ch = 300, gw = 160, gh = 120;
    const int dx = 25, dy = 25; // the camera moved this much between frames

    GrayFrame cut(int sx, int sy) {
      final Uint8List out = Uint8List(gw * gh);
      for (int y = 0; y < gh; y++) {
        for (int x = 0; x < gw; x++) {
          final int px = sx + (x * cw ~/ gw);
          final int py = sy + (y * ch ~/ gh);
          final int i = (py.clamp(0, ih - 1) * iw + px.clamp(0, iw - 1)) * 4;
          out[y * gw + x] =
              ((rgba[i] + rgba[i + 1] * 2 + rgba[i + 2]) ~/ 4).clamp(0, 255);
        }
      }
      return GrayFrame(out, gw, gh);
    }

    // ignore: avoid_print
    print('img ${img.width}x${img.height} rgba=${rgba.length} '
        'px0=${rgba[0]},${rgba[1]},${rgba[2]}');
    const int ox = 120, oy = 300;
    final GrayFrame a = cut(ox, oy);
    final GrayFrame b = cut(ox + dx, oy + dy);

    final MotionEstimator est = MotionEstimator();
    final Affine2? m = est.estimate(a, b);
    // ignore: avoid_print
    print('corners=${est.lastCorners} matched=${est.lastMatched} median=(${est.lastMedianDx.toStringAsFixed(2)},${est.lastMedianDy.toStringAsFixed(2)}) inliers=${est.lastInliers}');
    expect(m, isNotNull, reason: 'estimator rejected the frame pair');
    // ignore: avoid_print
    print('corners=${est.lastCorners} inliers=${est.lastInliers} '
        'tx=${m!.tx.toStringAsFixed(2)} ty=${m.ty.toStringAsFixed(2)} '
        'scale=${(m.a * m.a + m.c * m.c).toStringAsFixed(4)}');

    // Truth: content in B sits dx/dy pixels further left, scaled into grey space.
    final double exTx = -dx * gw / cw;
    final double exTy = -dy * gh / ch;
    expect((m.tx - exTx).abs() < 3.0, true,
        reason: 'tx=${m.tx} expected $exTx');
    expect((m.ty - exTy).abs() < 3.0, true,
        reason: 'ty=${m.ty} expected $exTy');

    // The normalized transform the app applies to strokes.
    final Affine2 n = AREngine.toNormalized(m, gw, gh);
    // ignore: avoid_print
    print('normalized dx=${n.tx.toStringAsFixed(4)} dy=${n.ty.toStringAsFixed(4)}');

    // A stroke drawn at a feature of the photo in frame A.
    const double strokeX = 0.62, strokeY = 0.44;
    final Offset moved = n.apply(const Offset(strokeX, strokeY));
    final double truthX = strokeX + exTx / gw;
    final double truthY = strokeY + exTy / gh;
    expect((moved.dx - truthX).abs() < 0.02, true,
        reason: 'stroke drifted: ${moved.dx} vs $truthX');
    expect((moved.dy - truthY).abs() < 0.02, true,
        reason: 'stroke drifted: ${moved.dy} vs $truthY');

    // Two rendered frames as visual evidence.
    Future<void> render(String out, int sx, int sy, Offset at) async {
      final ui.PictureRecorder rec = ui.PictureRecorder();
      final Canvas c = Canvas(rec);
      c.drawImageRect(
          img,
          Rect.fromLTWH(sx.toDouble(), sy.toDouble(), cw.toDouble(), ch.toDouble()),
          const Rect.fromLTWH(0, 0, 640, 480),
          Paint()..filterQuality = FilterQuality.medium);
      final Path p = Path()
        ..moveTo(at.dx * 640 - 120, at.dy * 480)
        ..quadraticBezierTo(at.dx * 640 - 40, at.dy * 480 - 70,
            at.dx * 640 + 30, at.dy * 480 - 10)
        ..lineTo(at.dx * 640 + 110, at.dy * 480 + 30);
      c.drawPath(
          p,
          Paint()
            ..color = const Color(0xFFFF4D6D)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 7
            ..strokeCap = StrokeCap.round);
      final ui.Image shot = await rec.endRecording().toImage(640, 480);
      final ByteData? png = await shot.toByteData(format: ui.ImageByteFormat.png);
      File(out).writeAsBytesSync(png!.buffer.asUint8List());
    }

    await render('/tmp/anchor_a.png', ox, oy, const Offset(strokeX, strokeY));
    await render('/tmp/anchor_b.png', ox + dx, oy + dy, moved);
    // ignore: avoid_print
    print('wrote /tmp/anchor_a.png and /tmp/anchor_b.png');
  });

  test('pan plus a step closer: scale and translation recovered, stroke holds', () async {
    final Uint8List bytes = File('assets/woman_hands.jpg').readAsBytesSync();
    final ui.Codec codec = await ui.instantiateImageCodec(bytes);
    final ui.Image img = (await codec.getNextFrame()).image;
    final ByteData? raw = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    final Uint8List rgba = raw!.buffer.asUint8List();
    final int iw = img.width, ih = img.height;

    const int gw = 160, gh = 120;
    const int sx1 = 120, sy1 = 300, cw1 = 400, ch1 = 300;
    const int sx2 = 132, sy2 = 308, cw2 = 384, ch2 = 288;

    GrayFrame cut(int sx, int sy, int cw, int ch) {
      final Uint8List out = Uint8List(gw * gh);
      for (int y = 0; y < gh; y++) {
        for (int x = 0; x < gw; x++) {
          final int px = sx + (x * cw ~/ gw);
          final int py = sy + (y * ch ~/ gh);
          final int i = (py.clamp(0, ih - 1) * iw + px.clamp(0, iw - 1)) * 4;
          out[y * gw + x] = ((rgba[i] + rgba[i + 1] * 2 + rgba[i + 2]) ~/ 4).clamp(0, 255);
        }
      }
      return GrayFrame(out, gw, gh);
    }

    final MotionEstimator est = MotionEstimator();
    final Affine2? m = est.estimate(cut(sx1, sy1, cw1, ch1), cut(sx2, sy2, cw2, ch2));
    expect(m, isNotNull, reason: 'estimator rejected a pan+zoom pair');
    final double scale = (m!.a * m.a + m.c * m.c);
    final double sRec = (m.a * m.a + m.c * m.c);
    // ignore: avoid_print
    print('pan+zoom: corners=${est.lastCorners} matched=${est.lastMatched} '
        'inliers=${est.lastInliers} tx=${m.tx.toStringAsFixed(2)} '
        'ty=${m.ty.toStringAsFixed(2)} scale=${(sRec == 0 ? 0 : m.a).toStringAsFixed(3)} '
        '${scale.toStringAsFixed(3)}');

    final double expScale = cw1 / cw2;
    final double expTx = (sx1 - sx2) * gw / cw2;
    final double expTy = (sy1 - sy2) * gh / ch2;
    final double gotScale = m.a;
    expect((gotScale - expScale).abs() < 0.04, true,
        reason: 'scale $gotScale expected $expScale');
    expect((m.tx - expTx).abs() < 4.0, true, reason: 'tx ${m.tx} expected $expTx');
    expect((m.ty - expTy).abs() < 4.0, true, reason: 'ty ${m.ty} expected $expTy');

    final Affine2 n = AREngine.toNormalized(m, gw, gh);
    const double ux = 0.62, uy = 0.44;
    final Offset moved = n.apply(const Offset(ux, uy));
    final double truthX = ux * (cw1 / cw2) + (sx1 - sx2) / cw2;
    final double truthY = uy * (ch1 / ch2) + (sy1 - sy2) / ch2;
    // ignore: avoid_print
    print('stroke: moved=(${moved.dx.toStringAsFixed(4)},${moved.dy.toStringAsFixed(4)}) '
        'truth=(${truthX.toStringAsFixed(4)},${truthY.toStringAsFixed(4)})');
    expect((moved.dx - truthX).abs() < 0.02, true);
    expect((moved.dy - truthY).abs() < 0.02, true);
  });

  test('a jump beyond the search window is rejected, not guessed', () async {
    final Uint8List bytes = File('assets/woman_hands.jpg').readAsBytesSync();
    final ui.Codec codec = await ui.instantiateImageCodec(bytes);
    final ui.Image img = (await codec.getNextFrame()).image;
    final ByteData? raw = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    final Uint8List rgba = raw!.buffer.asUint8List();
    final int iw = img.width, ih = img.height;
    const int gw = 160, gh = 120;
    GrayFrame cut(int sx, int sy) {
      final Uint8List out = Uint8List(gw * gh);
      for (int y = 0; y < gh; y++) {
        for (int x = 0; x < gw; x++) {
          final int px = sx + (x * 400 ~/ gw);
          final int py = sy + (y * 300 ~/ gh);
          final int i = (py.clamp(0, ih - 1) * iw + px.clamp(0, iw - 1)) * 4;
          out[y * gw + x] = ((rgba[i] + rgba[i + 1] * 2 + rgba[i + 2]) ~/ 4).clamp(0, 255);
        }
      }
      return GrayFrame(out, gw, gh);
    }
    final MotionEstimator est = MotionEstimator();
    final Affine2? m = est.estimate(cut(120, 300), cut(300, 420));
    // ignore: avoid_print
    print('big jump: corners=${est.lastCorners} matched=${est.lastMatched} '
        'inliers=${est.lastInliers} accepted=${m != null}');
    expect(m, isNull);
  });
}
