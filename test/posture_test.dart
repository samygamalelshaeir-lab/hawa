import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hawa/src/pose.dart';

List<Offset> body({double hipShift = 0, double shoulderTilt = 0}) {
  final List<Offset> p = List<Offset>.filled(33, const Offset(0.5, 0.5));
  p[kNose] = const Offset(0.5, 0.16);
  p[kLeftShoulder] = Offset(0.42, 0.28);
  p[kRightShoulder] = Offset(0.58, 0.28 + shoulderTilt);
  p[kLeftElbow] = const Offset(0.36, 0.40);
  p[kRightElbow] = const Offset(0.64, 0.40);
  p[kLeftWrist] = const Offset(0.34, 0.52);
  p[kRightWrist] = const Offset(0.66, 0.52);
  p[kLeftHip] = Offset(0.44 + hipShift, 0.55);
  p[kRightHip] = Offset(0.56 + hipShift, 0.55);
  p[kLeftKnee] = const Offset(0.44, 0.72);
  p[kRightKnee] = const Offset(0.56, 0.72);
  p[kLeftAnkle] = const Offset(0.45, 0.93);
  p[kRightAnkle] = const Offset(0.55, 0.93);
  return p;
}

void main() {
  test('a balanced full body produces no note', () {
    final PostureAnalyzer a = PostureAnalyzer();
    PostureNote? n;
    for (int i = 0; i < 10; i++) {
      n = a.update(PoseFrame(body(), 1, 0));
    }
    expect(n, isNull);
  });

  test('weight off one leg produces an observation, not a diagnosis', () {
    final PostureAnalyzer a = PostureAnalyzer();
    PostureNote? n;
    for (int i = 0; i < 10; i++) {
      n = a.update(PoseFrame(body(hipShift: 0.12), 1, 0));
    }
    expect(n, isNotNull);
    // ignore: avoid_print
    print('note: ${n!.text} (severity ${n.severity.toStringAsFixed(3)})');
    expect(n.text.contains('ملاحظة من الكاميرا'), true);
    expect(n.text.contains('دكتور'), true);
    expect(n.text.contains('كسر'), false);
    expect(n.text.contains('تشخيص'), false);
  });

  test('a half body in frame says nothing at all', () {
    final PostureAnalyzer a = PostureAnalyzer();
    final List<Offset> half = body(hipShift: 0.12);
    half[kLeftAnkle] = const Offset(0.45, 1.4);
    half[kRightAnkle] = const Offset(0.55, 1.4);
    PostureNote? n;
    for (int i = 0; i < 10; i++) {
      n = a.update(PoseFrame(half, 1, 0));
    }
    expect(n, isNull);
  });
}
