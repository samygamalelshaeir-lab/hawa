import 'package:flutter/widgets.dart';
import '../models.dart';
import '../pose.dart';

/// Platform camera + hand-tracking feed.
abstract class HandSource {
  Widget build(BuildContext context);
  Stream<HandFrame> get hands;
  Stream<GrayFrame> get grays;
  Stream<MaskFrame> get masks;
  Stream<PoseFrame> get poses;
  void setSegmentation(bool on);
  void setPose(bool on);
  Future<String> ensureCamera();
  void openSettings();
  Stream<String> get errors;
  void dispose();
}
