import 'dart:math' as math;
import 'dart:ui';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

/// MediaPipe pose: 33 landmarks, normalized 0..1, already mirrored.
class PoseFrame {
  final List<Offset> pts;
  final double score;
  final int tMs;
  const PoseFrame(this.pts, this.score, this.tMs);
  static const PoseFrame empty = PoseFrame(<Offset>[], 0, 0);
  bool get hasPose => pts.length >= 33;
}

const int kNose = 0;
const int kLeftShoulder = 11, kRightShoulder = 12;
const int kLeftElbow = 13, kRightElbow = 14;
const int kLeftWrist = 15, kRightWrist = 16;
const int kLeftHip = 23, kRightHip = 24;
const int kLeftKnee = 25, kRightKnee = 26;
const int kLeftAnkle = 27, kRightAnkle = 28;

const List<List<int>> kPoseBones = <List<int>>[
  <int>[11, 12], <int>[11, 23], <int>[12, 24], <int>[23, 24],
  <int>[11, 13], <int>[13, 15], <int>[12, 14], <int>[14, 16],
  <int>[23, 25], <int>[25, 27], <int>[24, 26], <int>[26, 28],
  <int>[27, 31], <int>[28, 32], <int>[0, 11], <int>[0, 12],
];

/// What the camera can see about how he is standing. Observations only:
/// this says nothing about bones, injuries or causes, and never diagnoses.
class PostureNote {
  final String text;
  final double severity;
  const PostureNote(this.text, this.severity);
}

class PostureAnalyzer {
  PostureNote? last;
  int _hits = 0;

  PostureNote? update(PoseFrame p) {
    if (!p.hasPose) {
      _hits = 0;
      return last;
    }
    // Only speak when the whole body is actually in frame: ankles visible and
    // well below the head. On a half-body or a bad detection, say nothing.
    final bool fullBody = p.pts[kLeftAnkle].dy > 0.25 &&
        p.pts[kRightAnkle].dy > 0.25 &&
        p.pts[kLeftAnkle].dy < 1.02 &&
        p.pts[kRightAnkle].dy < 1.02 &&
        (p.pts[kLeftAnkle].dy - p.pts[kNose].dy) > 0.35;
    if (!fullBody) {
      _hits = 0;
      last = null;
      return null;
    }
    final Offset hipL = p.pts[kLeftHip], hipR = p.pts[kRightHip];
    final Offset ankleL = p.pts[kLeftAnkle], ankleR = p.pts[kRightAnkle];
    final Offset shL = p.pts[kLeftShoulder], shR = p.pts[kRightShoulder];
    final double hipX = (hipL.dx + hipR.dx) / 2;
    final double ankleX = (ankleL.dx + ankleR.dx) / 2;
    final double shift = hipX - ankleX;
    final double shoulderTilt = (shL.dy - shR.dy).abs();

    PostureNote? note;
    if (shift.abs() > 0.055) {
      final bool toHisLeft = shift > 0; // mirrored view: screen right is his left
      note = PostureNote(
        toHisLeft
            ? 'ملاحظة من الكاميرا: وزنك باين إنه مش على رجلك اليسار. لو ده مستمر ومعاه ألم، يبقى تشوف دكتور.'
            : 'ملاحظة من الكاميرا: وزنك باين إنه مش على رجلك اليمين. لو ده مستمر ومعاه ألم، يبقى تشوف دكتور.',
        shift.abs(),
      );
    } else if (shoulderTilt > 0.045) {
      note = PostureNote(
        'ملاحظة من الكاميرا: كتافك مش على نفس المستوى. لو ده إحساس ثابت في يومك، يستاهل حد يشوفه.',
        shoulderTilt,
      );
    }
    if (note == null) {
      _hits = 0;
      return null;
    }
    _hits++;
    if (_hits >= 6) last = note;
    return last;
  }
}

class PosePainter {
  static void paint(
    Canvas canvas,
    Size size,
    PoseFrame pose, {
    double phase = 0,
    Color accent = const Color(0xFF9BF6FF),
  }) {
    if (!pose.hasPose) return;
    Offset at(int i) => Offset(pose.pts[i].dx * size.width, pose.pts[i].dy * size.height);

    // Torso fill, so the effect reads as sitting on the body.
    final Path torso = Path()
      ..moveTo(at(kLeftShoulder).dx, at(kLeftShoulder).dy)
      ..lineTo(at(kRightShoulder).dx, at(kRightShoulder).dy)
      ..lineTo(at(kRightHip).dx, at(kRightHip).dy)
      ..lineTo(at(kLeftHip).dx, at(kLeftHip).dy)
      ..close();
    canvas.drawPath(
        torso,
        Paint()
          ..shader = ui.Gradient.linear(at(kLeftShoulder), at(kRightHip), <Color>[
            accent.withValues(alpha: 0.30),
            const Color(0x007B2FF7),
          ]));

    for (final List<int> b in kPoseBones) {
      final Offset a = at(b[0]), c = at(b[1]);
      canvas.drawLine(
          a,
          c,
          Paint()
            ..color = accent.withValues(alpha: 0.22)
            ..strokeWidth = 16
            ..strokeCap = StrokeCap.round);
      canvas.drawLine(
          a,
          c,
          Paint()
            ..color = accent
            ..strokeWidth = 4
            ..strokeCap = StrokeCap.round);
    }
    for (int i = 11; i < 29; i++) {
      final Offset p = at(i);
      canvas.drawCircle(p, 6 + 1.5 * math.sin(phase * 3 + i), Paint()..color = const Color(0xFFFFFFFF));
      canvas.drawCircle(p, 3, Paint()..color = accent);
    }
  }
}
