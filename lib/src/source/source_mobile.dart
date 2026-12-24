import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models.dart';
import '../pose.dart';
import 'source.dart';

class MobileSource implements HandSource {
  MobileSource() {
    _sub = _channel.receiveBroadcastStream().listen(_onEvent);
  }

  static const EventChannel _channel = EventChannel('hawa/stream');
  static const MethodChannel _control = MethodChannel('hawa/control');
  final StreamController<HandFrame> _hands = StreamController<HandFrame>.broadcast();
  final StreamController<GrayFrame> _grays = StreamController<GrayFrame>.broadcast();
  final StreamController<MaskFrame> _masks = StreamController<MaskFrame>.broadcast();
  final StreamController<PoseFrame> _poses = StreamController<PoseFrame>.broadcast();
  final StreamController<String> _errors = StreamController<String>.broadcast();
  StreamSubscription<dynamic>? _sub;

  void _onEvent(dynamic raw) {
    if (raw is! Map) return;
    final Map<dynamic, dynamic> m = raw;
    final int t = (m['t'] as num?)?.toInt() ?? 0;
    if (m['hands'] != null) {
      final List<Hand> hands = <Hand>[];
      for (final dynamic h in (m['hands'] as List<dynamic>)) {
        final List<dynamic> flat = h as List<dynamic>;
        final List<Offset> pts = <Offset>[];
        for (int i = 0; i + 1 < flat.length; i += 2) {
          pts.add(Offset((flat[i] as num).toDouble(), (flat[i + 1] as num).toDouble()));
        }
        if (pts.length >= 21) hands.add(Hand(pts, 1.0, true));
      }
      _hands.add(HandFrame(hands, t));
    }
    if (m['gray'] != null) {
      _grays.add(GrayFrame(
          m['gray'] as Uint8List,
          (m['gw'] as num).toInt(),
          (m['gh'] as num).toInt()));
    }
    if (m['error'] != null) {
      _errors.add(m['error'] as String);
    }
    if (m['pose'] != null) {
      final List<dynamic> outer = m['pose'] as List<dynamic>;
      if (outer.isNotEmpty) {
        final List<dynamic> flat = outer.first as List<dynamic>;
        final List<Offset> pts = <Offset>[];
        for (int i = 0; i + 1 < flat.length; i += 2) {
          pts.add(Offset((flat[i] as num).toDouble(), (flat[i + 1] as num).toDouble()));
        }
        _poses.add(PoseFrame(pts, 1, t));
      }
    }
    if (m['mask'] != null) {
      _masks.add(MaskFrame(
          m['mask'] as Uint8List,
          (m['mw'] as num).toInt(),
          (m['mh'] as num).toInt()));
    }
  }

  @override
  Widget build(BuildContext context) => AndroidView(
        viewType: 'hawa/handview',
        creationParams: const <String, dynamic>{},
        creationParamsCodec: const StandardMessageCodec(),
      );

  @override
  Stream<HandFrame> get hands => _hands.stream;
  @override
  Stream<GrayFrame> get grays => _grays.stream;
  @override
  Stream<MaskFrame> get masks => _masks.stream;

  @override
  Stream<PoseFrame> get poses => _poses.stream;

  @override
  void setSegmentation(bool on) {
    _control.invokeMethod<void>('segmentation', on);
  }

  @override
  void setPose(bool on) {
    _control.invokeMethod<void>('pose', on);
  }

  @override
  Future<String> ensureCamera() async {
    try {
      final String? r = await _control.invokeMethod<String>('ensureCamera');
      return r ?? 'unknown';
    } catch (e) {
      return 'error:$e';
    }
  }

  @override
  void openSettings() {
    _control.invokeMethod<void>('openSettings');
  }

  @override
  Stream<String> get errors => _errors.stream;

  @override
  void dispose() {
    _sub?.cancel();
    _hands.close();
    _grays.close();
    _masks.close();
    _poses.close();
    _errors.close();
  }
}

HandSource createSource() => MobileSource();
