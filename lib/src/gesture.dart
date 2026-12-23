import 'dart:math' as math;
import 'dart:ui';
import 'models.dart';

const int kWrist = 0;
const int kThumbTip = 4;
const int kIndexMcp = 5;
const int kIndexTip = 8;
const int kMiddleMcp = 9;
const int kMiddleTip = 12;
const int kRingTip = 16;
const int kPinkyMcp = 17;
const int kPinkyTip = 20;

class GestureState {
  final bool hasHand;
  final Offset cursor;
  final Offset palm;
  final Offset indexTip;
  final Offset thumbTip;
  final double pinchRatio;
  final double handScale;
  final bool pinching;
  final bool pointing;
  final bool openPalm;
  final bool fist;
  final int fingers;
  final bool fingersJustChanged;
  final List<Offset> palmPolygon;
  final int tMs;

  const GestureState({
    required this.hasHand,
    required this.cursor,
    required this.palm,
    required this.indexTip,
    required this.thumbTip,
    required this.pinchRatio,
    required this.handScale,
    required this.pinching,
    required this.pointing,
    required this.openPalm,
    required this.fist,
    required this.fingers,
    required this.fingersJustChanged,
    required this.palmPolygon,
    required this.tMs,
  });

  static const GestureState none = GestureState(
    hasHand: false,
    cursor: Offset(0.5, 0.5),
    palm: Offset(0.5, 0.5),
    indexTip: Offset(0.5, 0.5),
    thumbTip: Offset(0.5, 0.5),
    pinchRatio: 1,
    handScale: 0.2,
    pinching: false,
    pointing: false,
    openPalm: false,
    fist: false,
    fingers: 0,
    fingersJustChanged: false,
    palmPolygon: <Offset>[],
    tMs: 0,
  );
}

double _d(Offset a, Offset b) => (a - b).distance;

bool _ext(Hand h, int tip, int pip) {
  final double w = _d(h.pts[tip], h.pts[kWrist]);
  final double p = _d(h.pts[pip], h.pts[kWrist]);
  return w > p * 1.12;
}

/// Turns landmark frames into stable, debounced gestures.
///
/// The finger count is committed only after the same count has held for
/// several consecutive frames and for a minimum time, so a colour does not
/// flicker while a hand is moving.
class GestureEngine {
  bool _pinching = false;
  final List<int> _recent = <int>[];
  int _stableFingers = 0;
  int _lastChangeMs = 0;
  Offset _cursor = const Offset(0.5, 0.5);
  Offset _palm = const Offset(0.5, 0.5);
  bool _justChanged = false;

  static const int minHoldFrames = 5;
  static const int minHoldMs = 300;

  GestureState update(HandFrame frame, int nowMs) {
    _justChanged = false;
    if (frame.hands.isEmpty) {
      _pinching = false;
      _recent.clear();
      _stableFingers = 0;
      return GestureState(
        hasHand: false,
        cursor: _cursor,
        palm: _palm,
        indexTip: _cursor,
        thumbTip: _cursor,
        pinchRatio: 1,
        handScale: 0.2,
        pinching: false,
        pointing: false,
        openPalm: false,
        fist: false,
        fingers: 0,
        fingersJustChanged: false,
        palmPolygon: const <Offset>[],
        tMs: nowMs,
      );
    }
    final Hand h = frame.hands.first;
    final double scale = math.max(_d(h.pts[kWrist], h.pts[kMiddleMcp]), 0.02);
    final double pinch = _d(h.pts[kThumbTip], h.pts[kIndexTip]) / scale;
    if (_pinching) {
      if (pinch > 0.62) _pinching = false;
    } else {
      if (pinch < 0.45) _pinching = true;
    }
    final bool index = _ext(h, kIndexTip, 6);
    final bool middle = _ext(h, kMiddleTip, 10);
    final bool ring = _ext(h, kRingTip, 14);
    final bool pinky = _ext(h, kPinkyTip, 18);
    final bool thumbExt = _d(h.pts[kThumbTip], h.pts[kPinkyMcp]) >
        _d(h.pts[3], h.pts[kPinkyMcp]) * 1.05;
    final int count = (thumbExt ? 1 : 0) +
        (index ? 1 : 0) +
        (middle ? 1 : 0) +
        (ring ? 1 : 0) +
        (pinky ? 1 : 0);

    _recent.add(count);
    if (_recent.length > minHoldFrames) _recent.removeAt(0);
    if (_recent.length == minHoldFrames && _recent.every((int c) => c == _recent.first)) {
      final int cand = _recent.first;
      if (cand != _stableFingers &&
          nowMs - _lastChangeMs >= minHoldMs &&
          cand <= 4 &&
          !_pinching) {
        _stableFingers = cand;
        _lastChangeMs = nowMs;
        _justChanged = true;
      }
    }

    final Offset tip = h.pts[kIndexTip];
    final Offset thumbPt = h.pts[kThumbTip];
    final Offset target = _pinching
        ? Offset((tip.dx + thumbPt.dx) / 2, (tip.dy + thumbPt.dy) / 2)
        : tip;
    _cursor = Offset(_cursor.dx + (target.dx - _cursor.dx) * 0.6,
        _cursor.dy + (target.dy - _cursor.dy) * 0.6);
    final Offset palmRaw = Offset(
        (h.pts[0].dx + h.pts[5].dx + h.pts[9].dx + h.pts[13].dx + h.pts[17].dx) / 5,
        (h.pts[0].dy + h.pts[5].dy + h.pts[9].dy + h.pts[13].dy + h.pts[17].dy) / 5);
    _palm = Offset(_palm.dx + (palmRaw.dx - _palm.dx) * 0.5,
        _palm.dy + (palmRaw.dy - _palm.dy) * 0.5);

    return GestureState(
      hasHand: true,
      cursor: _cursor,
      palm: _palm,
      indexTip: tip,
      thumbTip: thumbPt,
      pinchRatio: pinch,
      handScale: scale,
      pinching: _pinching,
      pointing: index && !middle && !ring && !pinky && !_pinching,
      openPalm: count == 5 && !_pinching,
      fist: count == 0 && !_pinching,
      fingers: _stableFingers,
      fingersJustChanged: _justChanged,
      palmPolygon: <Offset>[
        h.pts[0], h.pts[1], h.pts[2], h.pts[5], h.pts[9], h.pts[13], h.pts[17], h.pts[0]
      ],
      tMs: nowMs,
    );
  }
}
