import 'package:flutter_test/flutter_test.dart';
import 'package:hawa/src/gesture.dart';
import 'package:hawa/src/models.dart';
import 'package:flutter/painting.dart';

void main() {
  test('no hand yields no gesture', () {
    final GestureEngine e = GestureEngine();
    expect(e.update(HandFrame.empty, 0).hasHand, false);
  });
}
