import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Rect, Size;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show VoidCallback, kIsWeb;
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'face_embedder_stub.dart' if (dart.library.io) 'face_embedder_io.dart';

/// What the person has to do next, reported to the capture screen.
enum FaceStep { lookStraight, turnHead, blink, smile, holdStill, done }

class FaceProgress {
  final FaceStep step;
  final int shotsDone;
  final int shotsTotal;
  final bool faceOk; // exactly one, big-enough face is in view
  const FaceProgress(this.step, this.shotsDone, this.shotsTotal, this.faceOk);
}

/// Face capture for enrolment and login (taken from CS Gawda, same steps):
///  1. ML Kit tracks exactly one face and reads head angles / eye-open / smile probabilities.
///  2. LIVENESS: two random challenges (turn head, blink, smile -- random order) must be performed
///     before anything is captured, so a still photo can't pass. (This check runs on the device; it
///     stops casual photo/video replay, but a modified client could skip it -- the server cannot
///     verify it. Treat it as a deterrent, not a guarantee.)
///  3. Then [shots] frontal frames are cropped, fed through the MobileFaceNet model, averaged and
///     L2-normalised into one 192-number embedding. Shots that disagree with each other (e.g. two
///     different people swapped in) are discarded and the capture restarts.
class FaceCaptureService {
  CameraController? _controller;
  FaceDetector? _detector;
  final FaceEmbedder _embedder = FaceEmbedder();
  bool _busy = false;

  /// Android / iOS only (ML Kit + camera stream).
  static bool get isSupported => !kIsWeb && FaceEmbedder.supported && (Platform.isAndroid || Platform.isIOS);

  /// The face-login entry points simply don't appear when this returns null (web, no front camera).
  static Future<CameraDescription?> findFrontCamera() async {
    if (!isSupported) return null;
    try {
      final cameras = await availableCameras();
      for (final camera in cameras) {
        if (camera.lensDirection == CameraLensDirection.front) return camera;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  CameraController? get controller => _controller;

  Future<void> initialize(CameraDescription frontCamera) async {
    await _embedder.load();
    _detector = FaceDetector(
      options: FaceDetectorOptions(
        enableClassification: true, // eye-open + smile probabilities (liveness)
        enableTracking: true,
        performanceMode: FaceDetectorMode.fast,
      ),
    );
    _controller = CameraController(
      frontCamera,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
    );
    await _controller!.initialize();
  }

  // ---- the session ----------------------------------------------------------------------------

  Future<void> run({
    required int shots,
    required void Function(FaceProgress) onProgress,
    required void Function(List<double> embedding) onDone,
    required VoidCallback onTimeout,
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final controller = _controller;
    final detector = _detector;
    if (controller == null || detector == null) return;

    final rnd = math.Random.secure();
    final challenges = [FaceStep.turnHead, FaceStep.blink, FaceStep.smile]..shuffle(rnd);
    final todo = challenges.take(2).toList();
    var idx = 0;

    // per-challenge flags
    var sawFrontal = false, sawOpen = false, sawClosed = false, sawNeutral = false;
    final collected = <List<double>>[];
    var lastShot = DateTime.fromMillisecondsSinceEpoch(0);
    var done = false;

    void resetFlags() {
      sawFrontal = false;
      sawOpen = false;
      sawClosed = false;
      sawNeutral = false;
    }

    final timer = Timer(timeout, () async {
      if (done) return;
      done = true;
      await _stopStream();
      onTimeout();
    });

    await controller.startImageStream((CameraImage image) async {
      if (done || _busy) return;
      _busy = true;
      try {
        final input = _toInputImage(image, controller.description);
        if (input == null) return;
        final faces = await detector.processImage(input);

        final step = idx < todo.length ? todo[idx] : (collected.length < shots ? FaceStep.holdStill : FaceStep.done);
        FaceProgress progress(bool ok) => FaceProgress(
            idx < todo.length ? step : FaceStep.holdStill, collected.length, shots, ok);

        if (faces.length != 1) {
          onProgress(progress(false));
          return;
        }
        final face = faces.first;
        final sideways = controller.description.sensorOrientation % 180 == 90;
        final uprightWidth = sideways ? image.height : image.width;
        if (face.boundingBox.width < 0.28 * uprightWidth) {
          onProgress(progress(false)); // too far away
          return;
        }
        onProgress(progress(true));

        final yaw = face.headEulerAngleY ?? 0;
        final pitch = face.headEulerAngleX ?? 0;
        final roll = face.headEulerAngleZ ?? 0;
        final left = face.leftEyeOpenProbability;
        final right = face.rightEyeOpenProbability;
        final smile = face.smilingProbability;
        final bothOpen = left != null && right != null && left > 0.7 && right > 0.7;
        final bothClosed = left != null && right != null && left < 0.25 && right < 0.25;

        // ---- liveness challenges ----
        if (idx < todo.length) {
          var passed = false;
          switch (todo[idx]) {
            case FaceStep.turnHead:
              if (yaw.abs() < 10) sawFrontal = true;
              if (sawFrontal && yaw.abs() >= 22) passed = true;
            case FaceStep.blink:
              if (bothOpen && !sawClosed) sawOpen = true;
              if (sawOpen && bothClosed) sawClosed = true;
              if (sawClosed && bothOpen) passed = true;
            case FaceStep.smile:
              if (smile != null && smile < 0.35) sawNeutral = true;
              if (sawNeutral && smile != null && smile > 0.8) passed = true;
            default:
              break;
          }
          if (passed) {
            idx++;
            resetFlags();
          }
          return;
        }

        // ---- capture frontal shots ----
        final frontal = yaw.abs() < 12 && pitch.abs() < 15 && roll.abs() < 15 && bothOpen;
        if (!frontal) return;
        if (DateTime.now().difference(lastShot) < const Duration(milliseconds: 450)) return;
        lastShot = DateTime.now();

        final embedding = _embedFrame(image, controller.description, face.boundingBox);
        if (embedding == null) return;
        collected.add(embedding);
        onProgress(FaceProgress(FaceStep.holdStill, collected.length, shots, true));

        if (collected.length >= shots) {
          final mean = _meanNormalised(collected);
          // every shot must agree with the average -- otherwise start the capture over
          final consistent = collected.every((e) => _dot(e, mean) >= 0.6);
          if (!consistent) {
            collected.clear();
            return;
          }
          done = true;
          timer.cancel();
          await _stopStream();
          onProgress(FaceProgress(FaceStep.done, shots, shots, true));
          onDone(mean);
        }
      } catch (_) {
        // one bad frame -- the next one will do
      } finally {
        _busy = false;
      }
    });
  }

  Future<void> _stopStream() async {
    try {
      if (_controller?.value.isStreamingImages ?? false) await _controller?.stopImageStream();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await _stopStream();
    await _controller?.dispose();
    await _detector?.close();
    _embedder.close();
    _controller = null;
    _detector = null;
  }

  // ---- embedding maths ------------------------------------------------------------------------

  static double _dot(List<double> a, List<double> b) {
    var s = 0.0;
    for (var i = 0; i < a.length; i++) {
      s += a[i] * b[i];
    }
    return s;
  }

  static List<double> _meanNormalised(List<List<double>> list) {
    final n = list.first.length;
    final mean = List<double>.filled(n, 0);
    for (final e in list) {
      for (var i = 0; i < n; i++) {
        mean[i] += e[i] / list.length;
      }
    }
    final norm = math.sqrt(mean.fold<double>(0, (s, e) => s + e * e));
    return norm == 0 ? mean : mean.map((e) => e / norm).toList();
  }

  // ---- frame -> face crop -> embedding --------------------------------------------------------

  List<double>? _embedFrame(CameraImage image, CameraDescription camera, Rect box) {
    final raw = Platform.isAndroid ? _fromNv21(image) : _fromBgra(image);
    if (raw == null) return null;
    // ML Kit reports the box in the UPRIGHT image, so rotate the raw sensor frame the same way.
    final upright = camera.sensorOrientation == 0 ? raw : img.copyRotate(raw, angle: camera.sensorOrientation);

    // square crop around the face, 15% margin, clamped to the frame
    final side = math.max(box.width, box.height) * 1.15;
    final cx = box.center.dx, cy = box.center.dy;
    var x = (cx - side / 2).round(), y = (cy - side / 2).round();
    var s = side.round();
    x = x.clamp(0, upright.width - 1).toInt();
    y = y.clamp(0, upright.height - 1).toInt();
    s = math.min(s, math.min(upright.width - x, upright.height - y));
    if (s < 40) return null;

    final crop = img.copyCrop(upright, x: x, y: y, width: s, height: s);
    return _embedder.embed(crop);
  }

  img.Image? _fromNv21(CameraImage c) {
    if (c.planes.isEmpty) return null;
    final w = c.width, h = c.height;
    final bytes = c.planes.first.bytes;
    if (bytes.length < w * h * 3 ~/ 2) return null;
    final out = img.Image(width: w, height: h);
    final ySize = w * h;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final yy = bytes[y * w + x];
        final uv = ySize + (y >> 1) * w + (x & ~1);
        final v = bytes[uv] - 128;
        final u = bytes[uv + 1] - 128;
        final r = (yy + 1.402 * v).round().clamp(0, 255);
        final g = (yy - 0.344136 * u - 0.714136 * v).round().clamp(0, 255);
        final b = (yy + 1.772 * u).round().clamp(0, 255);
        out.setPixelRgb(x, y, r, g, b);
      }
    }
    return out;
  }

  img.Image? _fromBgra(CameraImage c) {
    if (c.planes.isEmpty) return null;
    final w = c.width, h = c.height;
    final plane = c.planes.first;
    final bytes = plane.bytes;
    final stride = plane.bytesPerRow;
    final out = img.Image(width: w, height: h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * stride + x * 4;
        out.setPixelRgb(x, y, bytes[i + 2], bytes[i + 1], bytes[i]);
      }
    }
    return out;
  }

  InputImage? _toInputImage(CameraImage image, CameraDescription description) {
    try {
      final rotation =
          InputImageRotationValue.fromRawValue(description.sensorOrientation) ?? InputImageRotation.rotation0deg;
      final format = InputImageFormatValue.fromRawValue(image.format.raw) ??
          (Platform.isAndroid ? InputImageFormat.nv21 : InputImageFormat.bgra8888);
      final bytes = image.planes.isNotEmpty ? image.planes.first.bytes : null;
      if (bytes == null) return null;
      return InputImage.fromBytes(
        bytes: bytes,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation,
          format: format,
          bytesPerRow: image.planes.first.bytesPerRow,
        ),
      );
    } catch (_) {
      return null;
    }
  }
}
