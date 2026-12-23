import 'package:flutter/widgets.dart';
import '../models.dart';

/// Platform camera + hand-tracking feed.
abstract class HandSource {
  Widget build(BuildContext context);
  Stream<HandFrame> get hands;
  Stream<GrayFrame> get grays;
  Stream<MaskFrame> get masks;
  void setSegmentation(bool on);
  void dispose();
}
