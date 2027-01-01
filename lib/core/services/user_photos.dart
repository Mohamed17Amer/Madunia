import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';

/// Profile photos live in their own small documents (`userPhotos/{uid}`) so the
/// user documents that every list streams stay light. The user document only
/// carries `photoRev` (when the photo last changed): no rev = no photo.
class UserPhotos {
  UserPhotos._();

  static final Map<String, Future<Uint8List?>> _cache = {};

  static DocumentReference<Map<String, dynamic>> _doc(String uid) =>
      Refs.db.collection('userPhotos').doc(uid);

  /// The photo for [uid] at revision [rev] (cached per revision).
  static Future<Uint8List?> get(String uid, int rev) =>
      _cache.putIfAbsent('$uid@$rev', () async {
        try {
          final d = await _doc(uid).get();
          final b64 = d.data()?['b64'] as String?;
          return b64 == null || b64.isEmpty ? null : base64Decode(b64);
        } catch (_) {
          return null;
        }
      });

  static Future<void> set(String uid, Uint8List png) async {
    final rev = DateTime.now().millisecondsSinceEpoch;
    _cache['$uid@$rev'] = Future.value(png);
    await _doc(uid).set({'b64': base64Encode(png), 'updatedAt': FieldValue.serverTimestamp()});
    await Refs.usersCol().doc(uid).update({'photoRev': rev});
  }

  static Future<void> remove(String uid) async {
    await Refs.usersCol().doc(uid).update({'photoRev': FieldValue.delete()});
    await _doc(uid).delete();
  }
}
