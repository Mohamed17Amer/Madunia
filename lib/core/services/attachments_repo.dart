import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';
import '../models/app_user.dart';
import '../models/records.dart';

/// Files (photos of bills, receipts, broken things) kept inside Firestore.
///
/// Why not Firebase Storage: Storage now needs the paid Blaze plan. Firestore
/// works on the free plan; each file is split into base64 chunks (< 1 MiB per
/// document). Photos are compressed on the phone before upload.
class AttachmentsRepo {
  const AttachmentsRepo();

  static const maxBytes = 3 * 1024 * 1024; // 3 MB per file
  static const _chunkBytes = 600 * 1024; // ~800 KB once base64-encoded

  Stream<List<AttachmentMeta>> watch(String ownerPath) {
    return Refs.attachmentsCol()
        .where('ownerPath', isEqualTo: ownerPath)
        .snapshots()
        .map((s) {
          final list =
              s.docs.map((d) => AttachmentMeta.fromMap(d.data(), d.id)).toList();
          list.sort((a, b) => (a.createdAt ?? DateTime(2100))
              .compareTo(b.createdAt ?? DateTime(2100)));
          return list;
        });
  }

  /// Uploads [bytes] and bumps `attachmentsCount` on [ownerDoc] if given.
  Future<String> upload({
    required String ownerPath,
    required Uint8List bytes,
    required String name,
    required String mime,
    required AppUser by,
    DocumentReference<Map<String, dynamic>>? ownerDoc,
  }) async {
    if (bytes.length > maxBytes) throw const FileTooLarge();
    final meta = Refs.attachmentsCol().doc();
    final count = (bytes.length / _chunkBytes).ceil().clamp(1, 100);
    for (var i = 0; i < count; i++) {
      final start = i * _chunkBytes;
      final end = (start + _chunkBytes).clamp(0, bytes.length);
      await meta.collection(Refs.chunks).doc('$i').set({
        'i': i,
        'data': base64Encode(bytes.sublist(start, end)),
      });
    }
    await meta.set({
      'ownerPath': ownerPath,
      'name': name,
      'mime': mime,
      'size': bytes.length,
      'chunkCount': count,
      'uploadedById': by.id,
      'uploadedByName': by.displayName,
      'createdAt': FieldValue.serverTimestamp(),
    });
    if (ownerDoc != null) {
      await ownerDoc.update({'attachmentsCount': FieldValue.increment(1)});
    }
    return meta.id;
  }

  final _cache = const _BytesCache();

  Future<Uint8List> load(AttachmentMeta meta) async {
    final cached = _cache.get(meta.id);
    if (cached != null) return cached;
    final snap = await Refs.attachmentsCol()
        .doc(meta.id)
        .collection(Refs.chunks)
        .get();
    final parts = snap.docs.toList()
      ..sort((a, b) => (a.data()['i'] as num).compareTo(b.data()['i'] as num));
    final builder = BytesBuilder(copy: false);
    for (final p in parts) {
      builder.add(base64Decode(p.data()['data'] as String));
    }
    final bytes = builder.toBytes();
    _cache.put(meta.id, bytes);
    return bytes;
  }

  Future<AttachmentMeta?> getMeta(String id) async {
    final d = await Refs.attachmentsCol().doc(id).get();
    final data = d.data();
    return data == null ? null : AttachmentMeta.fromMap(data, d.id);
  }

  Future<void> delete(
    AttachmentMeta meta, {
    DocumentReference<Map<String, dynamic>>? ownerDoc,
  }) async {
    final chunks =
        await Refs.attachmentsCol().doc(meta.id).collection(Refs.chunks).get();
    final batch = Refs.db.batch();
    for (final c in chunks.docs) {
      batch.delete(c.reference);
    }
    batch.delete(Refs.attachmentsCol().doc(meta.id));
    await batch.commit();
    _cache.remove(meta.id);
    if (ownerDoc != null) {
      try {
        await ownerDoc.update({'attachmentsCount': FieldValue.increment(-1)});
      } catch (_) {}
    }
  }
}

class FileTooLarge implements Exception {
  const FileTooLarge();
}

/// Tiny in-memory cache so scrolling a list doesn't re-download photos.
class _BytesCache {
  const _BytesCache();
  static final Map<String, Uint8List> _m = {};
  static const _max = 40;

  Uint8List? get(String k) => _m[k];
  void put(String k, Uint8List v) {
    if (_m.length >= _max) _m.remove(_m.keys.first);
    _m[k] = v;
  }

  void remove(String k) => _m.remove(k);
}
