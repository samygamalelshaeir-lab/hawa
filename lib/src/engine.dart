import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'dart:ui';

import 'game.dart';
import 'gesture.dart';
import 'models.dart';
import 'motion.dart';
import 'pose.dart';
import 'recognizer.dart';

enum AppMode { draw, game, write, body }

class Stroke {
  final List<Offset> pts;
  final Color color;
  final double width;
  Stroke(this.pts, this.color, this.width);
}

const List<Color> palette = <Color>[
  Color(0xFFFF4D6D),
  Color(0xFF4DEE9B),
  Color(0xFF4DA6FF),
  Color(0xFFFFD54D),
];

const List<String> paletteNames = <String>['أحمر', 'أخضر', 'أزرق', 'أصفر'];

class AREngine {
  AREngine(this.recognizer);

  final Recognizer recognizer;
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  AppMode mode = AppMode.draw;
  GestureState g = GestureState.none;
  final List<Stroke> strokes = <Stroke>[];
  Stroke? _current;
  Color color = palette[0];
  double width = 6;
  bool cutout = false;
  bool portal = true;
  bool showHelp = true;

  final MotionEstimator motion = MotionEstimator();
  GrayFrame? _prevGray;
  int anchorAccepted = 0;
  int anchorFrames = 0;
  Affine2? lastMotion;

  ui.Image? maskImage;
  bool _decodingMask = false;

  final List<List<Offset>> ink = <List<Offset>>[];
  List<Offset>? _inkCurrent;
  Recognition? recognized;
  int _lastInkMs = 0;
  int _recognizeAt = 0;

  final SlicerGame game = SlicerGame();
  PoseFrame pose = PoseFrame.empty;
  PostureNote? note;
  final PostureAnalyzer posture = PostureAnalyzer();
  int _openPalmSince = 0;
  int _fistSince = 0;
  Stroke? _dragStroke;
  Offset? _dragPrev;
  int _lastFrameMs = 0;
  double fps = 0;

  void touch() {
    revision.value++;
  }

  void setMode(AppMode m) {
    mode = m;
    strokes.clear();
    ink.clear();
    recognized = null;
    _current = null;
    _inkCurrent = null;
    if (m == AppMode.game) game.reset();
    touch();
  }

  void clearAll() {
    strokes.clear();
    ink.clear();
    recognized = null;
    _current = null;
    _inkCurrent = null;
    touch();
  }

  void undo() {
    if (strokes.isNotEmpty) strokes.removeLast();
    touch();
  }

  void setColorIndex(int i) {
    if (i >= 0 && i < palette.length) {
      color = palette[i];
      touch();
    }
  }

  // ---- camera motion / anchoring -------------------------------------------

  void onGray(GrayFrame f, int nowMs) {
    anchorFrames++;
    final GrayFrame? prev = _prevGray;
    _prevGray = f;
    if (prev == null) return;
    final Affine2? m = motion.estimate(prev, f);
    if (m == null) return;
    lastMotion = m;
    anchorAccepted++;
    _applyMotion(m, f.w, f.h);
  }

  /// Converts a pixel-space camera-motion estimate into the normalized
  /// preview space the strokes are stored in. Public so the anchor test drives
  /// exactly the code the app runs.
  static Affine2 toNormalized(Affine2 m, int w, int h) => Affine2(
        m.a,
        m.b * h / w,
        m.c * w / h,
        m.d,
        m.tx / w,
        m.ty / h,
      );

  void _applyMotion(Affine2 m, int w, int h) {
    final Affine2 n = toNormalized(m, w, h);
    for (final Stroke s in strokes) {
      for (int i = 0; i < s.pts.length; i++) {
        s.pts[i] = n.apply(s.pts[i]);
      }
    }
    if (_current != null) {
      for (int i = 0; i < _current!.pts.length; i++) {
        _current!.pts[i] = n.apply(_current!.pts[i]);
      }
    }
    touch();
  }

  // ---- segmentation mask ---------------------------------------------------

  void onPose(PoseFrame p) {
    pose = p;
    note = posture.update(p);
    touch();
  }

  void onMask(MaskFrame m) {
    if (_decodingMask) return;
    _decodingMask = true;
    final Uint8List rgba = Uint8List(m.w * m.h * 4);
    for (int i = 0; i < m.w * m.h; i++) {
      final int a = m.data[i];
      rgba[i * 4] = 0;
      rgba[i * 4 + 1] = 0;
      rgba[i * 4 + 2] = 0;
      rgba[i * 4 + 3] = a;
    }
    ui.decodeImageFromPixels(rgba, m.w, m.h, ui.PixelFormat.rgba8888, (ui.Image img) {
      maskImage?.dispose();
      maskImage = img;
      _decodingMask = false;
      touch();
    });
  }

  // ---- per-frame gesture handling -----------------------------------------

  void update(GestureState gs, int nowMs) {
    final int dt = _lastFrameMs == 0 ? 16 : (nowMs - _lastFrameMs);
    _lastFrameMs = nowMs;
    final double dts = (dt.clamp(1, 100)) / 1000.0;
    fps = fps == 0 ? 60 : fps * 0.9 + (1 / dts) * 0.1;
    g = gs;

    if (gs.fingersJustChanged && mode == AppMode.draw) {
      setColorIndex(gs.fingers - 1);
    }

    if (mode == AppMode.body) {
      touch();
      return;
    }

    if (mode == AppMode.game) {
      game.update(dts, gs.hasHand ? gs.cursor : null);
      touch();
      return;
    }

    if (mode == AppMode.write) {
      _updateInk(gs, nowMs);
      touch();
      return;
    }

    // draw mode
    if (!gs.hasHand) {
      _current = null;
      _dragStroke = null;
      _openPalmSince = 0;
      _fistSince = 0;
      touch();
      return;
    }

    if (gs.pinching) {
      _openPalmSince = 0;
      _fistSince = 0;
      _dragStroke = null;
      final double w = (2.0 + ((gs.pinchRatio - 0.12).clamp(0.0, 0.5) / 0.5) * 14.0);
      width = w;
      if (_current == null) {
        _current = Stroke(<Offset>[gs.cursor], color, w);
        strokes.add(_current!);
      } else {
        _current!.pts.add(gs.cursor);
        if (_current!.pts.length > 4000) {
          _current!.pts.removeAt(0);
        }
      }
      touch();
      return;
    }

    if (_current != null) {
      _current = null;
      touch();
    }

    if (gs.pointing) {
      _openPalmSince = 0;
      _fistSince = 0;
      if (_dragStroke == null) {
        _dragStroke = _hitTest(gs.cursor);
        _dragPrev = gs.cursor;
      } else if (_dragPrev != null) {
        final Offset d = gs.cursor - _dragPrev!;
        for (int i = 0; i < _dragStroke!.pts.length; i++) {
          _dragStroke!.pts[i] = _dragStroke!.pts[i] + d;
        }
        _dragPrev = gs.cursor;
        touch();
      }
      return;
    }
    _dragStroke = null;

    if (gs.openPalm) {
      _fistSince = 0;
      if (_openPalmSince == 0) _openPalmSince = nowMs;
      if (nowMs - _openPalmSince > 650 && strokes.isNotEmpty) {
        strokes.clear();
        _openPalmSince = nowMs + 100000;
        touch();
      }
      return;
    }
    _openPalmSince = 0;

    if (gs.fist) {
      if (_fistSince == 0) _fistSince = nowMs;
      if (nowMs - _fistSince > 900) {
        cutout = !cutout;
        _fistSince = nowMs + 100000;
        touch();
      }
      return;
    }
    _fistSince = 0;
    touch();
  }

  Stroke? _hitTest(Offset p) {
    for (int i = strokes.length - 1; i >= 0; i--) {
      final Stroke s = strokes[i];
      for (int j = 0; j < s.pts.length; j += 3) {
        if ((s.pts[j] - p).distance < 0.03) return s;
      }
    }
    return null;
  }

  void _updateInk(GestureState gs, int nowMs) {
    if (gs.hasHand && gs.pinching) {
      _lastInkMs = nowMs;
      _inkCurrent ??= <Offset>[gs.cursor];
      if (_inkCurrent!.isEmpty ||
          (_inkCurrent!.last - gs.cursor).distance > 0.004) {
        _inkCurrent!.add(gs.cursor);
      }
      touch();
      return;
    }
    if (_inkCurrent != null) {
      if (_inkCurrent!.length > 1) ink.add(_inkCurrent!);
      _inkCurrent = null;
      _lastInkMs = nowMs;
      _recognizeAt = nowMs + 900;
    }
    if (_recognizeAt > 0 && nowMs > _recognizeAt && ink.isNotEmpty) {
      _recognizeAt = 0;
      recognized = recognizer.recognize(ink);
      touch();
    }
  }

  List<Offset> get currentInk => _inkCurrent ?? <Offset>[];
}
