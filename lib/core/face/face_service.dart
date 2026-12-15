import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:madunia_face/madunia_face.dart';

/// Camera face login (CS Gawda style). The face "fingerprint" (192 numbers
/// from MobileFaceNet) and, for PIN accounts, the PIN are kept ONLY on this
/// phone's secure storage — never uploaded. Android / iOS only.
class FaceService {
  const FaceService();

  static const _storage = FlutterSecureStorage(mOptions: MacOsOptions(usesDataProtectionKeychain: false));
  static String _embKey(String uid) => 'face_emb_$uid';
  static String _pinKey(String uid) => 'face_pin_$uid';

  /// Cosine similarity needed to accept a face (embeddings are L2-normalised).
  static const threshold = 0.72;

  bool get supported => FaceEngine.isSupported;

  Future<bool> isEnrolled(String uid) async {
    if (!supported) return false;
    try {
      return await _storage.containsKey(key: _embKey(uid));
    } catch (_) {
      return false;
    }
  }

  Future<void> enroll(String uid, List<double> embedding, {String? pin}) async {
    await _storage.write(key: _embKey(uid), value: jsonEncode(embedding));
    if (pin != null) {
      await _storage.write(key: _pinKey(uid), value: pin);
    } else {
      await _storage.delete(key: _pinKey(uid));
    }
  }

  Future<void> disable(String uid) async {
    try {
      await _storage.delete(key: _embKey(uid));
      await _storage.delete(key: _pinKey(uid));
    } catch (_) {}
  }

  Future<String?> savedPin(String uid) async {
    try {
      return await _storage.read(key: _pinKey(uid));
    } catch (_) {
      return null;
    }
  }

  Future<void> updatePinIfEnrolled(String uid, String pin) async {
    if (await isEnrolled(uid)) await _storage.write(key: _pinKey(uid), value: pin);
  }

  /// Compares a fresh capture with the enrolled face.
  Future<double> similarity(String uid, List<double> probe) async {
    final raw = await _storage.read(key: _embKey(uid));
    if (raw == null) return 0;
    final saved = (jsonDecode(raw) as List).map((e) => (e as num).toDouble()).toList();
    if (saved.length != probe.length) return 0;
    var dot = 0.0, na = 0.0, nb = 0.0;
    for (var i = 0; i < saved.length; i++) {
      dot += saved[i] * probe[i];
      na += saved[i] * saved[i];
      nb += probe[i] * probe[i];
    }
    if (na == 0 || nb == 0) return 0;
    return dot / (math.sqrt(na) * math.sqrt(nb));
  }

  Future<bool> matches(String uid, List<double> probe) async => await similarity(uid, probe) >= threshold;
}
