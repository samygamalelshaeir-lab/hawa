import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'src/engine.dart';
import 'src/gesture.dart';
import 'src/models.dart';
import 'src/pose.dart';
import 'src/recognizer.dart';
import 'src/scene.dart';
import 'src/source/source.dart';
import 'src/source/source_stub.dart' if (dart.library.io) 'src/source/source_mobile.dart';
import 'src/templates.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final String raw = await rootBundle.loadString('assets/templates.json');
  final Recognizer rec = Recognizer(<Template>[
    ...builtinTemplates(),
    ...Recognizer.fromJson(raw).templates,
  ]);
  runApp(HawaApp(recognizer: rec));
}

class HawaApp extends StatelessWidget {
  const HawaApp({super.key, required this.recognizer});
  final Recognizer recognizer;
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'هوا',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: const Color(0xFF05060A),
        colorScheme: const ColorScheme.dark(primary: Color(0xFF9BF6FF)),
      ),
      home: LiveScreen(recognizer: recognizer),
    );
  }
}

class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key, required this.recognizer});
  final Recognizer recognizer;
  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> with SingleTickerProviderStateMixin {
  late final AREngine _engine = AREngine(widget.recognizer);
  late final HandSource _source = createSource();
  final GestureEngine _gestures = GestureEngine();
  late final Ticker _ticker;
  final List<StreamSubscription<dynamic>> _subs = <StreamSubscription<dynamic>>[];
  double _phase = 0;
  GestureState _latest = GestureState.none;
  int _frameCount = 0;
  String _camState = 'unknown';
  String? _camError;
  double _measuredFps = 0;
  int _fpsStamp = 0;

  @override
  void initState() {
    super.initState();
    _subs.add(_source.hands.listen((HandFrame f) {
      _latest = _gestures.update(f, f.tMs);
      _frameCount++;
    }));
    _subs.add(_source.grays.listen((GrayFrame f) {
      _engine.onGray(f, DateTime.now().millisecondsSinceEpoch);
    }));
    _subs.add(_source.masks.listen(_engine.onMask));
    _subs.add(_source.poses.listen(_engine.onPose));
    _subs.add(_source.errors.listen((String e) {
      setState(() => _camError = e);
    }));
    _askForCamera();
    _ticker = createTicker(_tick)..start();
  }

  Future<void> _askForCamera() async {
    final String r = await _source.ensureCamera();
    if (!mounted) return;
    setState(() {
      _camState = r;
      if (r == 'granted') _camError = null;
    });
  }

  void _tick(Duration _) {
    final int now = DateTime.now().millisecondsSinceEpoch;
    _engine.update(_latest, now);
    _phase += 0.016;
    if (now - _fpsStamp > 1000) {
      _measuredFps = _frameCount * 1000.0 / math.max(1, now - _fpsStamp);
      _frameCount = 0;
      _fpsStamp = now;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    for (final StreamSubscription<dynamic> s in _subs) {
      s.cancel();
    }
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: _camState == 'granted'
                ? _source.build(context)
                : Container(color: const Color(0xFF0B0D14)),
          ),
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(painter: ScenePainter(_engine, _phase)),
            ),
          ),
          if (_camState != 'granted' || _camError != null)
            Positioned.fill(child: _cameraCard()),
          Positioned(top: 0, left: 0, right: 0, child: _topBar()),
          Positioned(bottom: 0, left: 0, right: 0, child: _bottom()),
        ],
      ),
    );
  }

  Widget _cameraCard() {
    String title;
    String body;
    String action = '';
    VoidCallback? onTap;
    if (_camError != null) {
      title = 'الكاميرا مشتغلتش';
      body = 'السبب: $_camError';
      action = 'جرب تاني';
      onTap = _askForCamera;
    } else if (_camState == 'blocked') {
      title = 'الكاميرا مقفولة';
      body = 'صلاحية الكاميرا متقفلة من إعدادات الموبايل. افتح الإعدادات وفعّل "الكاميرا" لتطبيق هوا، وبعدين ارجع.';
      action = 'افتح الإعدادات';
      onTap = () {
        _source.openSettings();
      };
    } else if (_camState == 'denied') {
      title = 'محتاجين الكاميرا';
      body = 'التطبيق بيرسم بالكاميرا، ومن غيرها مفيش حاجة تتعرض.';
      action = 'اسمح بالكاميرا';
      onTap = _askForCamera;
    } else if (_camState == 'pending' || _camState == 'unknown') {
      title = 'بنجهز الكاميرا';
      body = 'لو مطلعتش شاشة الصلاحية، دوس تحت.';
      action = 'اسمح بالكاميرا';
      onTap = _askForCamera;
    } else {
      title = 'الكاميرا مش جاهزة';
      body = 'الحالة: $_camState';
      action = 'جرب تاني';
      onTap = _askForCamera;
    }
    return Container(
      color: const Color(0xF205060A),
      alignment: Alignment.center,
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(title,
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            Text(body,
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF9AA4B6), height: 1.6)),
            const SizedBox(height: 20),
            if (onTap != null)
              FilledButton(
                onPressed: onTap,
                child: Text(action, textDirection: TextDirection.rtl),
              ),
          ],
        ),
      ),
    );
  }

  Widget _topBar() {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            Row(
              textDirection: TextDirection.rtl,
              children: <Widget>[
                _chip('ارسم', AppMode.draw),
                const SizedBox(width: 6),
                _chip('العب', AppMode.game),
                const SizedBox(width: 6),
                _chip('اكتب', AppMode.write),
                const SizedBox(width: 6),
                _chip('الجسم', AppMode.body),
                const Spacer(),
                _icon(Icons.undo, () => _engine.undo()),
                _icon(Icons.delete_outline, () => _engine.clearAll()),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              textDirection: TextDirection.rtl,
              children: <Widget>[
                _icon(Icons.content_cut, () {
                  setState(() {
                    _engine.cutout = !_engine.cutout;
                  });
                  _source.setSegmentation(_engine.cutout);
                }, on: _engine.cutout),
                _icon(Icons.blur_circular, () {
                  setState(() {
                    _engine.portal = !_engine.portal;
                  });
                }, on: _engine.portal),
                const Spacer(),
                Text(
                  '${_measuredFps.toStringAsFixed(0)} إطار/ث',
                  textDirection: TextDirection.rtl,
                  style: const TextStyle(color: Color(0xFF7B8496), fontSize: 11),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, AppMode m) {
    final bool on = _engine.mode == m;
    return GestureDetector(
      onTap: () => setState(() {
        _engine.setMode(m);
        _source.setPose(m == AppMode.body);
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: on ? const Color(0xFF9BF6FF) : const Color(0x66101820),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(label,
            style: TextStyle(
                color: on ? const Color(0xFF05060A) : const Color(0xFFE6EDF6),
                fontWeight: FontWeight.w700,
                fontSize: 13)),
      ),
    );
  }

  Widget _icon(IconData icon, VoidCallback onTap, {bool on = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: on ? const Color(0x339BF6FF) : const Color(0x66101820),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(icon, size: 20, color: on ? const Color(0xFF9BF6FF) : const Color(0xFFE6EDF6)),
      ),
    );
  }

  Widget _bottom() {
    final Recognition? r = _engine.recognized;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (_engine.mode == AppMode.write && r != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xE6101820),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  textDirection: TextDirection.rtl,
                  children: <Widget>[
                    Expanded(
                      child: Text(r.text,
                          textDirection: TextDirection.rtl,
                          style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy, size: 18),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: r.text));
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('اتنسخ')));
                      },
                    ),
                  ],
                ),
              ),
            Text(
              _hint(),
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF9AA4B6), fontSize: 12, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  String _hint() {
    switch (_engine.mode) {
      case AppMode.draw:
        return 'اقرص بإصبعين عشان ترسم · افتح كفك ثانية واحدة يمسح الكل · '
            'عدد الصوابع بيغير اللون · القرصة الواسعة بتخلي الفرشاة أتخن';
      case AppMode.game:
        return 'قطّع الفواكه بطرف صباعك · ٣ محاولات';
      case AppMode.write:
        return 'اكتب في الهوا بإصبعك، وارفع إيدك: النص بيظهر لوحده';
      case AppMode.body:
        return 'وضع الجسم: الهيكل بيتحرك مع كل حركة. الملاحظات وصف لما الكاميرا شايفاه، مش تشخيص';
    }
  }
}
