import 'dart:typed_data';
import 'dart:ui';

/// 21 MediaPipe hand landmarks, normalized 0..1, already mirrored for a front camera.
class Hand {
  final List<Offset> pts;
  final double score;
  final bool isRight;
  const Hand(this.pts, this.score, this.isRight);
  Offset operator [](int i) => pts[i];
}

class HandFrame {
  final List<Hand> hands;
  final int tMs;
  const HandFrame(this.hands, this.tMs);
  static const HandFrame empty = HandFrame(<Hand>[], 0);
}

class GrayFrame {
  final Uint8List data;
  final int w;
  final int h;
  const GrayFrame(this.data, this.w, this.h);
}

class MaskFrame {
  final Uint8List data;
  final int w;
  final int h;
  const MaskFrame(this.data, this.w, this.h);
}
