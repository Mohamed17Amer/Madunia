import 'dart:math' as math;

import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

/// Same model and maths as CS Gawda. Runs the bundled MobileFaceNet model: 112x112 RGB face crop in, 192-number embedding out
/// (L2-normalised here, so cosine similarity is a plain dot product everywhere else).
class FaceEmbedder {
  static const bool supported = true;
  static const int inputSize = 112;
  static const int outputSize = 192;
  Interpreter? _interpreter;

  Future<void> load() async {
    _interpreter ??= await Interpreter.fromAsset('packages/madunia_face/assets/mobilefacenet.tflite');
  }

  List<double> embed(img.Image face) {
    final interpreter = _interpreter;
    if (interpreter == null) throw StateError('FaceEmbedder.load() was not called.');
    final resized = img.copyResize(face, width: inputSize, height: inputSize);

    // (pixel - 127.5) / 128 -- the normalisation this MobileFaceNet export was trained with.
    final input = [
      List.generate(inputSize, (y) => List.generate(inputSize, (x) {
            final p = resized.getPixel(x, y);
            return [(p.r - 127.5) / 128.0, (p.g - 127.5) / 128.0, (p.b - 127.5) / 128.0];
          })),
    ];
    final output = [List<double>.filled(outputSize, 0.0)];
    interpreter.run(input, output);

    final v = output[0];
    final norm = math.sqrt(v.fold<double>(0, (s, e) => s + e * e));
    return norm == 0 ? v : v.map((e) => e / norm).toList();
  }

  void close() {
    _interpreter?.close();
    _interpreter = null;
  }
}
