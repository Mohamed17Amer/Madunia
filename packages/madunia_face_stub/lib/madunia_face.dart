/// Lite build: same API as packages/madunia_face, but face login is not included.
library;

import 'package:flutter/widgets.dart';

class FaceTexts {
  final String title;
  final String showFace;
  final String turnHead;
  final String blink;
  final String smile;
  final String holdStill;
  final String lookStraight;
  final String timeout;
  final String retry;
  const FaceTexts({
    required this.title,
    required this.showFace,
    required this.turnHead,
    required this.blink,
    required this.smile,
    required this.holdStill,
    required this.lookStraight,
    required this.timeout,
    required this.retry,
  });
}

enum FaceCaptureError { unsupported, noCamera, cancelled }

class FaceEngine {
  FaceEngine._();
  static bool get isSupported => false;
  static const bool included = false;
  static Future<(List<double>?, FaceCaptureError?)> capture(
    BuildContext context, {
    required FaceTexts texts,
    int shots = 3,
  }) async => (null, FaceCaptureError.unsupported);
}
