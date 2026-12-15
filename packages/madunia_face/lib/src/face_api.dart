import 'package:flutter/material.dart';

import 'face_capture_page.dart';
import 'face_capture_service.dart';

/// Texts shown on the camera screen (the app passes its translations).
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

/// Why a capture produced no face print.
enum FaceCaptureError { unsupported, noCamera, cancelled }

/// Entry point used by the app. Everything camera / ML specific stays inside
/// this package, so the app depends only on this small API.
class FaceEngine {
  FaceEngine._();

  /// This build includes face login and the device can run it.
  static bool get isSupported => FaceCaptureService.isSupported;

  /// True for the full build, false for Lite.
  static const bool included = true;

  /// Opens the camera; returns the face print (192 numbers) or an error.
  static Future<(List<double>?, FaceCaptureError?)> capture(
    BuildContext context, {
    required FaceTexts texts,
    int shots = 3,
  }) async {
    if (!isSupported) return (null, FaceCaptureError.unsupported);
    final cam = await FaceCaptureService.findFrontCamera();
    if (cam == null) return (null, FaceCaptureError.noCamera);
    if (!context.mounted) return (null, FaceCaptureError.cancelled);
    final e = await Navigator.of(context).push<List<double>>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => FaceCapturePage(frontCamera: cam, shots: shots, texts: texts)),
    );
    return e == null ? (null, FaceCaptureError.cancelled) : (e, null);
  }
}
