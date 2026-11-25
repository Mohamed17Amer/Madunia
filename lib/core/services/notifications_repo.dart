import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';
import '../models/app_user.dart';
import '../models/records.dart';

/// In-app notifications (real-time through Firestore streams).
class NotificationsRepo {
  const NotificationsRepo();

  Stream<List<AppNotification>> watchFor(String userId) {
    // Single-field query (no composite index needed); sorted on the client.
    return Refs.notificationsCol()
        .where('userId', isEqualTo: userId)
        .snapshots()
        .map((s) {
          final list = s.docs
              .map((d) => AppNotification.fromMap(d.data(), d.id))
              .toList();
          list.sort((a, b) => (b.createdAt ?? DateTime(2100))
              .compareTo(a.createdAt ?? DateTime(2100)));
          return list;
        });
  }

  Future<void> send({
    required Iterable<String> userIds,
    required String title,
    required String body,
    String type = 'system',
    String? apartmentId,
    AppUser? from,
    String? filesPath,
  }) async {
    final ids = userIds.where((e) => e.isNotEmpty).toSet().toList();
    if (ids.isEmpty) return;
    // Firestore batches hold up to 500 writes.
    for (var i = 0; i < ids.length; i += 400) {
      final batch = Refs.db.batch();
      for (final uid in ids.skip(i).take(400)) {
        if (from != null && uid == from.id) continue;
        batch.set(Refs.notificationsCol().doc(), {
          'userId': uid,
          'title': title,
          'body': body,
          'type': type,
          'read': false,
          'apartmentId': apartmentId,
          'fromName': from?.displayName ?? '',
          'filesPath': ?filesPath,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
    }
  }

  Future<void> markRead(String id) =>
      Refs.notificationsCol().doc(id).update({'read': true});

  Future<void> markAllRead(List<AppNotification> list) async {
    final unread = list.where((n) => !n.read).toList();
    for (var i = 0; i < unread.length; i += 400) {
      final batch = Refs.db.batch();
      for (final n in unread.skip(i).take(400)) {
        batch.update(Refs.notificationsCol().doc(n.id), {'read': true});
      }
      await batch.commit();
    }
  }

  Future<void> delete(String id) => Refs.notificationsCol().doc(id).delete();

  Future<void> clearRead(List<AppNotification> list) async {
    final read = list.where((n) => n.read).toList();
    for (var i = 0; i < read.length; i += 400) {
      final batch = Refs.db.batch();
      for (final n in read.skip(i).take(400)) {
        batch.delete(Refs.notificationsCol().doc(n.id));
      }
      await batch.commit();
    }
  }
}
