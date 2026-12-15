import 'package:image/image.dart' as img;

/// Web build: no tflite runtime (it needs dart:ffi), so face login is simply unavailable there.
class FaceEmbedder {
  static const bool supported = false;
  Future<void> load() async => throw UnsupportedError('Face recognition is not available on this platform.');
  List<double> embed(img.Image face) => throw UnsupportedError('Face recognition is not available on this platform.');
  void close() {}
}
