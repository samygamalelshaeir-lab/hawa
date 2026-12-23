import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;
import 'dart:ui_web' as ui_web;

import 'src/engine.dart';
import 'src/gesture.dart';
import 'src/models.dart';
import 'src/recognizer.dart';
import 'src/pose.dart';
import 'src/scene.dart';
import 'src/templates.dart';

@JS('hawaInit')
external JSPromise<JSString> _init();
@JS('hawaSetSource')
external JSPromise<JSString> _setSource(JSString url);
@JS('hawaFrame')
external JSString _frame(JSNumber px, JSNumber py, JSNumber zoom);
@JS('hawaMask')
external JSString _mask();
@JS('hawaReport')
external void _report(JSString s);
@JS('hawaCameraStart')
external JSPromise<JSString> _cameraStart(JSObject video);
@JS('hawaCameraFrame')
external JSString _cameraFrame();
@JS('hawaInitPose')
external JSPromise<JSString> _initPose();
@JS('hawaPoseFrame')
external JSString _poseFrame(JSNumber px, JSNumber py, JSNumber zoom);

enum Scenario { camera, body, track, fingers, draw, anchor, write }

String scenarioName(Scenario s) {
  switch (s) {
    case Scenario.camera:
      return 'الكاميرا — ارسم بإيدك';
    case Scenario.body:
      return 'وضع الجسم';
    case Scenario.track:
      return 'تتبع حقيقي (MediaPipe)';
    case Scenario.fingers:
      return 'عدّ الصوابع';
    case Scenario.draw:
      return 'الرسم والفرشاة';
    case Scenario.anchor:
      return 'تثبيت الرسم في المشهد';
    case Scenario.write:
      return 'كتابة عربية → نص';
  }
}

web.HTMLVideoElement? _video;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _video = web.HTMLVideoElement()
    ..autoplay = true
    ..muted = true
    ..setAttribute('playsinline', 'true');
  ui_web.platformViewRegistry.registerViewFactory(
      'hawa-camera', (int viewId) => _video!);
  final String raw = await rootBundle.loadString('assets/templates.json');
  final Recognizer rec = Recognizer(<Template>[
    ...builtinTemplates(),
    ...Recognizer.fromJson(raw).templates,
  ]);
  final String samplesRaw = await rootBundle.loadString('assets/handwriting_samples.json');
  runApp(HarnessApp(recognizer: rec, samples: samplesRaw));
}

class HarnessApp extends StatelessWidget {
  const HarnessApp({super.key, required this.recognizer, required this.samples});
  final Recognizer recognizer;
  final String samples;
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark(useMaterial3: true),
        home: HarnessScreen(recognizer: recognizer, samples: samples),
      );
}

class HarnessScreen extends StatefulWidget {
  const HarnessScreen({super.key, required this.recognizer, required this.samples});
  final Recognizer recognizer;
  final String samples;
  @override
  State<HarnessScreen> createState() => _HarnessScreenState();
}

class _HarnessScreenState extends State<HarnessScreen> {
  final AREngine _engine = AREngine(Recognizer(<Template>[]));
  final GestureEngine _gestures = GestureEngine();
  Timer? _timer;
  Scenario _scenario = Scenario.camera;
  bool _cameraOn = false;
  bool _poseOn = false;
  PoseFrame _pose = PoseFrame.empty;
  PostureNote? _note;
  final PostureAnalyzer _posture = PostureAnalyzer();
  double _poseMs = 0;
  GestureState _latest = GestureState.none;
  int _frames = 0;
  int _fps = 0;
  int _fpsStamp = 0;
  double _mpMs = 0;
  int _mpCount = 0;
  String _status = 'بيحمّل الموديل…';
  double _pan = 0;
  double _zoom = 1;
  int _tick = 0;
  ui.Image? _photo;
  Map<String, dynamic> _frameInfo = <String, dynamic>{'sx': 0, 'sy': 0, 'cw': 1, 'ch': 1};
  int _stableFingers = 0;
  double _phase = 0;
  final Map<String, Uint8List> _photoBytes = <String, Uint8List>{};
  List<List<Offset>>? _writeStrokes;

  @override
  void initState() {
    super.initState();
    final String? q = Uri.base.queryParameters['s'];
    if (q != null) {
      for (final Scenario s in Scenario.values) {
        if (s.name == q) _scenario = s;
      }
    }
    if (_scenario == Scenario.write) _engine.mode = AppMode.write;
    _boot();
  }

  Future<void> _boot() async {
    try {
      final String ok = (await _init().toDart).toDart;
      if (_scenario != Scenario.camera) await _loadPhoto('assets/woman_hands.jpg');
      setState(() => _status = 'الموديل جاهز ($ok)');
      _timer = Timer.periodic(const Duration(milliseconds: 33), (_) => _step());
      _fpsStamp = DateTime.now().millisecondsSinceEpoch;
    } catch (e) {
      setState(() => _status = 'فشل التحميل: $e');
    }
  }

  Future<void> _loadPhoto(String path) async {
    final ByteData data = await rootBundle.load(path);
    final Uint8List bytes = data.buffer.asUint8List();
    final ui.Codec codec = await ui.instantiateImageCodec(bytes);
    final ui.Image img = (await codec.getNextFrame()).image;
    _photo = img;
    _photoBytes[path] = bytes;
    await (await _setSource(('assets/' + path).toJS).toDart).toDart;
    if (mounted) setState(() {});
  }

  void _step() {
    _tick++;
    final int now = DateTime.now().millisecondsSinceEpoch;
    _frames++;
    if (now - _fpsStamp > 1000) {
      _fps = _frames;
      _frames = 0;
      _fpsStamp = now;
    }
    switch (_scenario) {
      case Scenario.camera:
        _runCamera();
        break;
      case Scenario.body:
        _runBody();
        break;
      case Scenario.track:
        _pan = 20 + 18 * math.sin(_tick / 45);
        _runFrame();
        break;
      case Scenario.fingers:
        if (_tick % 70 == 1) {
          final int i = (_tick ~/ 70) % 3;
          final String p = i == 0
              ? 'assets/pointing_up.jpg'
              : i == 1
                  ? 'assets/victory.jpg'
                  : 'assets/woman_hands.jpg';
          _loadPhoto(p);
        }
        _runFrame();
        break;
      case Scenario.draw:
        _runScripted(pinch: true, extended: 1, cursor: _drawCursor());
        break;
      case Scenario.anchor:
        if (_tick < 40) {
          _pan = 20;
          _runScripted(pinch: true, extended: 1, cursor: const Offset(0.42, 0.5));
        } else {
          _pan = 20 + (_tick - 40) * 1.6;
          _runFrame();
        }
        break;
      case Scenario.write:
        _runWrite();
        break;
    }
    _phase += 0.016;
    if (_tick % 30 == 0) {
      final String r = jsonEncode(<String, dynamic>{
        'scenario': _scenario.name,
        'mp_ms': double.parse(_mpMs.toStringAsFixed(2)),
        'mp_samples': _mpCount,
        'ui_fps': _fps,
        'fingers': _stableFingers,
        'anchor_accepted': _engine.anchorAccepted,
        'anchor_frames': _engine.anchorFrames,
        'strokes': _engine.strokes.length,
        'ink_points': _engine.ink.fold<int>(0, (int a, List<Offset> s) => a + s.length),
        'recognized': _engine.recognized?.text,
        'recognized_d': _engine.recognized?.score,
        'status': _status,
      });
      _report(r.toJS);
    }
    if (_tick % 6 == 0) setState(() {});
  }

  void _startCamera() {
    if (_cameraOn) return;
    setState(() => _cameraOn = true);
    _cameraStart(_video!).toDart.then((JSString v) {
      if (mounted) setState(() => _status = 'الكاميرا شغالة');
    }).catchError((Object e) {
      if (mounted) {
        setState(() {
          _cameraOn = false;
          _status = 'الكاميرا مش متاحة: $e';
        });
      }
    });
  }

  void _startPose() {
    if (_poseOn) return;
    setState(() => _poseOn = true);
    _initPose().toDart.then((JSString v) async {
      await _loadPhoto('assets/pose.jpg');
      if (mounted) setState(() => _status = 'موديل الجسم جاهز');
    }).catchError((Object e) {
      if (mounted) setState(() => _status = 'موديل الجسم فشل: $e');
    });
  }

  void _runBody() {
    if (!_poseOn) {
      _startPose();
      return;
    }
    final Map<String, dynamic> m =
        jsonDecode(_poseFrame(_pan.toJS, 20.toJS, _zoom.toJS).toDart) as Map<String, dynamic>;
    _frameInfo = m;
    final double ms = (m['ms'] as num).toDouble();
    if (ms > 0) _poseMs = _poseMs == 0 ? ms : _poseMs * 0.8 + ms * 0.2;
    final List<dynamic> flat = m['pose'] as List<dynamic>;
    final List<Offset> pts = <Offset>[];
    for (int i = 0; i + 1 < flat.length; i += 2) {
      pts.add(Offset((flat[i] as num).toDouble(), (flat[i + 1] as num).toDouble()));
    }
    _pose = PoseFrame(pts, 1, _tick * 33);
    _note = _posture.update(_pose);
  }

  void _runCamera() {
    if (!_cameraOn) return;
    final Map<String, dynamic> m =
        jsonDecode(_cameraFrame().toDart) as Map<String, dynamic>;
    final double ms = (m['ms'] as num).toDouble();
    if (ms > 0) {
      _mpMs = _mpMs == 0 ? ms : _mpMs * 0.8 + ms * 0.2;
      _mpCount++;
    }
    final List<Hand> hands = <Hand>[];
    for (final dynamic h in (m['hands'] as List<dynamic>)) {
      final List<dynamic> flat = h as List<dynamic>;
      final List<Offset> pts = <Offset>[];
      for (int i = 0; i + 1 < flat.length; i += 2) {
        pts.add(Offset((flat[i] as num).toDouble(), (flat[i + 1] as num).toDouble()));
      }
      if (pts.length >= 21) hands.add(Hand(pts, 1, true));
    }
    final HandFrame f = HandFrame(hands, _tick * 33);
    _latest = _gestures.update(f, _tick * 33);
    _stableFingers = _latest.fingers;
    _engine.update(_latest, _tick * 33);
    final String g = m['gray'] as String? ?? '';
    if (g.isNotEmpty && _tick % 3 == 0) {
      _engine.onGray(GrayFrame(base64Decode(g), 160, 120), _tick * 33);
    }
  }

  Offset _drawCursor() {
    final double t = _tick / 90.0;
    return Offset(0.30 + 0.40 * math.sin(t * 2.2), 0.35 + 0.22 * math.cos(t * 3.1));
  }

  void _runFrame() {
    final String raw = _frame(_pan.toJS, 20.toJS, _zoom.toJS).toDart;
    final Map<String, dynamic> m = jsonDecode(raw) as Map<String, dynamic>;
    _frameInfo = m;
    final double ms = (m['ms'] as num).toDouble();
    if (ms > 0) {
      _mpMs = _mpMs == 0 ? ms : _mpMs * 0.8 + ms * 0.2;
      _mpCount++;
    }
    final List<Hand> hands = <Hand>[];
    for (final dynamic h in (m['hands'] as List<dynamic>)) {
      final List<dynamic> flat = h as List<dynamic>;
      final List<Offset> pts = <Offset>[];
      for (int i = 0; i + 1 < flat.length; i += 2) {
        pts.add(Offset((flat[i] as num).toDouble(), (flat[i + 1] as num).toDouble()));
      }
      if (pts.length >= 21) hands.add(Hand(pts, 1, true));
    }
    final HandFrame f = HandFrame(hands, _tick * 33);
    _latest = _gestures.update(f, _tick * 33);
    _stableFingers = _latest.fingers;
    _engine.update(_latest, _tick * 33);
    final String g = m['gray'] as String? ?? '';
    if (g.isNotEmpty) {
      _engine.onGray(GrayFrame(base64Decode(g), m['gw'] as int, m['gh'] as int), _tick * 33);
    }
  }

  void _runScripted({required bool pinch, required int extended, required Offset cursor}) {
    final List<Offset> pts = scriptedHand(cursor: cursor, pinch: pinch, extended: extended);
    final HandFrame f = HandFrame(<Hand>[Hand(pts, 1, true)], _tick * 33);
    _latest = _gestures.update(f, _tick * 33);
    _stableFingers = _latest.fingers;
    _engine.update(_latest, _tick * 33);
    if (_tick % 3 == 0) {
      final String raw = _frame(_pan.toJS, 20.toJS, _zoom.toJS).toDart;
      final Map<String, dynamic> m = jsonDecode(raw) as Map<String, dynamic>;
      _frameInfo = m;
      final String g = m['gray'] as String? ?? '';
      if (g.isNotEmpty) {
        _engine.onGray(GrayFrame(base64Decode(g), m['gw'] as int, m['gh'] as int), _tick * 33);
      }
    }
  }

  void _runWrite() {
    if (_writeStrokes == null) {
      final dynamic data = jsonDecode(widget.samples);
      for (final dynamic w in (data['words'] as List<dynamic>)) {
        if ((w['t'] as String) == 'سلام') {
          _writeStrokes = <List<Offset>>[
            for (final dynamic s in (w['s'] as List<dynamic>))
              <Offset>[
                for (final dynamic p in (s as List<dynamic>))
                  Offset((p[0] as num).toDouble() * 0.6 + 0.2, (p[1] as num).toDouble() * 0.6 + 0.2)
              ]
          ];
        }
      }
      if (_writeStrokes != null) {
        _engine.mode = AppMode.write;
        _engine.ink
          ..clear()
          ..addAll(_writeStrokes!);
        _engine.recognized = widget.recognizer.recognize(_writeStrokes!);
        _engine.touch();
      }
    }
    if (_tick % 5 == 0) {
      final String raw = _frame(_pan.toJS, 20.toJS, _zoom.toJS).toDart;
      _frameInfo = jsonDecode(raw) as Map<String, dynamic>;
    }
  }

  void _setScenario(Scenario s) {
    setState(() {
      _scenario = s;
      _engine.clearAll();
      _engine.mode = s == Scenario.write ? AppMode.write : AppMode.draw;
      _writeStrokes = null;
      _tick = 0;
      _pan = 20;
      _cameraOn = false;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF05060A),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: Stack(
                children: <Widget>[
                  if (_scenario == Scenario.camera)
                    Positioned.fill(
                      child: HtmlElementView(viewType: 'hawa-camera'),
                    ),
                  if (_scenario == Scenario.camera && !_cameraOn)
                    Positioned.fill(
                      child: Container(
                        color: const Color(0xE605060A),
                        alignment: Alignment.center,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Text('هوا',
                                style: TextStyle(fontSize: 44, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 6),
                            const Text('ارسم في الهوا بإيدك',
                                textDirection: TextDirection.rtl,
                                style: TextStyle(color: Color(0xFF9AA4B6))),
                            const SizedBox(height: 24),
                            FilledButton(
                              onPressed: _startCamera,
                              child: const Text('شغّل الكاميرا',
                                  textDirection: TextDirection.rtl,
                                  style: TextStyle(fontSize: 16)),
                            ),
                            const SizedBox(height: 12),
                            Text(_status,
                                textDirection: TextDirection.rtl,
                                style: const TextStyle(
                                    color: Color(0xFF7B8496), fontSize: 12)),
                          ],
                        ),
                      ),
                    ),
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: HarnessPainter(_engine, _photo, _frameInfo, _phase,
                            pose: _pose, note: _note, bodyMode: _scenario == Scenario.body),
                      ),
                    ),
                  ),
                  Positioned(left: 12, top: 12, child: _hud()),
                ],
              ),
            ),
            _bar(),
          ],
        ),
      ),
    );
  }

  Widget _hud() {
    final String lines = <String>[
      'الوضع: ${scenarioName(_scenario)}',
      'استنتاج MediaPipe: ${_mpMs.toStringAsFixed(1)} ms (${_mpCount} قياس)',
      'إطارات الواجهة: $_fps/ث',
      'الصوابع (بعد التثبيت): $_stableFingers',
      'التثبيت: ${_engine.anchorAccepted}/${_engine.anchorFrames}',
      'الحالة: $_status',
      if (_scenario == Scenario.body) 'استنتاج الجسم: ${_poseMs.toStringAsFixed(1)} ms',
      if (_note != null) 'ملاحظة: ${_note!.text}',
    ].join('\n');
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xCC0A0F16),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(lines,
          textDirection: TextDirection.rtl,
          style: const TextStyle(fontSize: 12, height: 1.5, color: Color(0xFFE6EDF6))),
    );
  }

  Widget _bar() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (final Scenario s in Scenario.values)
            Padding(
              padding: const EdgeInsets.all(6),
              child: TextButton(
                onPressed: () => _setScenario(s),
                style: TextButton.styleFrom(
                  backgroundColor:
                      _scenario == s ? const Color(0xFF9BF6FF) : const Color(0xFF111A24),
                  foregroundColor:
                      _scenario == s ? const Color(0xFF05060A) : const Color(0xFFE6EDF6),
                ),
                child: Text(scenarioName(s),
                    textDirection: TextDirection.rtl,
                    style: const TextStyle(fontSize: 12)),
              ),
            ),
        ],
      ),
    );
  }
}

class HarnessPainter extends CustomPainter {
  HarnessPainter(this.e, this.photo, this.info, this.phase,
      {this.pose = PoseFrame.empty, this.note, this.bodyMode = false})
      : super(repaint: e.revision);
  final AREngine e;
  final ui.Image? photo;
  final Map<String, dynamic> info;
  final double phase;
  final PoseFrame pose;
  final PostureNote? note;
  final bool bodyMode;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect dst = Offset.zero & size;
    if (photo != null) {
      final double sx = (info['sx'] as num?)?.toDouble() ?? 0;
      final double sy = (info['sy'] as num?)?.toDouble() ?? 0;
      final double cw = (info['cw'] as num?)?.toDouble() ?? photo!.width.toDouble();
      final double ch = (info['ch'] as num?)?.toDouble() ?? photo!.height.toDouble();
      canvas.drawImageRect(
          photo!,
          Rect.fromLTWH(sx, sy, math.max(1, cw), math.max(1, ch)),
          dst,
          Paint()..filterQuality = FilterQuality.low);
    }
    if (bodyMode) {
      PosePainter.paint(canvas, size, pose, phase: phase);
      final PostureNote? n = note;
      if (n != null) {
        final TextPainter tp = TextPainter(
          textDirection: TextDirection.rtl,
          text: TextSpan(
              text: n.text,
              style: const TextStyle(
                  color: Color(0xFFFFE082), fontSize: 13, height: 1.5)),
        )..layout(maxWidth: size.width - 60);
        final Rect box = Rect.fromLTWH(30, size.height - tp.height - 90, tp.width + 24, tp.height + 20);
        canvas.drawRRect(
            RRect.fromRectAndRadius(box, const Radius.circular(12)),
            Paint()..color = const Color(0xE60A0F16));
        tp.paint(canvas, Offset(box.left + 12, box.top + 10));
      }
      return;
    }
    ScenePainter(e, phase).paint(canvas, size);
  }

  @override
  bool shouldRepaint(covariant HarnessPainter old) => true;
}

List<Offset> scriptedHand({
  required Offset cursor,
  bool pinch = false,
  int extended = 1,
}) {
  final List<Offset> p = List<Offset>.filled(21, cursor);
  const double s = 0.22;
  final Offset wrist = cursor + const Offset(0, 0.55 * s);
  p[0] = wrist;
  p[1] = cursor + const Offset(-0.32 * s, 0.28 * s);
  p[2] = cursor + const Offset(-0.46 * s, 0.10 * s);
  p[3] = cursor + const Offset(-0.52 * s, -0.06 * s);
  p[4] = pinch ? cursor + const Offset(-0.06 * s, -0.30 * s) : cursor + const Offset(-0.58 * s, -0.24 * s);
  const List<double> dx = <double>[-0.22, -0.08, 0.06, 0.20];
  for (int f = 0; f < 4; f++) {
    final Offset mcp = cursor + Offset(dx[f] * s, -0.10 * s);
    final int b = 5 + f * 4;
    final bool up = f < extended;
    final double len = up ? 0.42 : 0.14;
    p[b] = mcp;
    p[b + 1] = mcp + Offset(0, -len * 0.4 * s);
    p[b + 2] = mcp + Offset(0, -len * 0.75 * s);
    p[b + 3] = mcp + Offset(0, -len * s);
  }
  if (pinch) {
    p[8] = p[4];
    p[7] = p[4] + const Offset(0, 0.03 * s);
    p[6] = p[4] + const Offset(0.02 * s, 0.07 * s);
  }
  return p;
}
