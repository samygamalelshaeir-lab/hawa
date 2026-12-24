import 'dart:async';
import 'package:flutter/material.dart';
import '../models.dart';
import '../pose.dart';
import 'source.dart';

class NullSource implements HandSource {
  @override
  Widget build(BuildContext context) => Container(
        color: const Color(0xFF0B0D14),
        alignment: Alignment.center,
        child: const Text('الكاميرا بتشتغل على الموبايل',
            textDirection: TextDirection.rtl,
            style: TextStyle(color: Color(0xFF8B93A7), fontSize: 16)),
      );
  @override
  Stream<HandFrame> get hands => const Stream<HandFrame>.empty();
  @override
  Stream<GrayFrame> get grays => const Stream<GrayFrame>.empty();
  @override
  Stream<MaskFrame> get masks => const Stream<MaskFrame>.empty();
  @override
  Stream<PoseFrame> get poses => const Stream<PoseFrame>.empty();
  @override
  void setSegmentation(bool on) {}
  @override
  void setPose(bool on) {}
  @override
  Future<String> ensureCamera() async => 'granted';
  @override
  void openSettings() {}
  @override
  Stream<String> get errors => const Stream<String>.empty();
  @override
  void dispose() {}
}

HandSource createSource() => NullSource();
