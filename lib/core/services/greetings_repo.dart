import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';
import '../models/app_user.dart';
import '../models/greeting.dart';
import '../models/records.dart';
import 'attachments_repo.dart';
import 'notifications_repo.dart';

class GreetingsRepo {
  const GreetingsRepo();

  /// Active greetings visible to [aptId] (platform ones + the apartment's own).
  Stream<List<Greeting>> watchFor(String? aptId) => Refs.greetingsCol()
      .where('active', isEqualTo: true)
      .snapshots()
      .map((s) => s.docs.map((d) => Greeting.fromMap(d.data(), d.id)).where((g) => g.isFor(aptId)).toList()
        ..sort((a, b) => (b.startsAt ?? DateTime(2000)).compareTo(a.startsAt ?? DateTime(2000))));

  /// Everything the platform owner sent, or one apartment's greetings (manager).
  Stream<List<Greeting>> watchManaged({String? aptId}) {
    final q = aptId == null
        ? Refs.greetingsCol().where('scope', isEqualTo: 'platform')
        : Refs.greetingsCol().where('apartmentId', isEqualTo: aptId);
    return q.snapshots().map((s) => s.docs.map((d) => Greeting.fromMap(d.data(), d.id)).toList()
      ..sort((a, b) => (b.createdAt ?? DateTime(2100)).compareTo(a.createdAt ?? DateTime(2100))));
  }

  /// Creates / edits a greeting; [push] sends a notification to everybody it targets.
  Future<String> save({
    String? id,
    required AppUser by,
    required String scope,
    String? apartmentId,
    required String season,
    required String title,
    required String message,
    String? imageId,
    String? audioId,
    required DateTime startsAt,
    required DateTime endsAt,
    bool push = true,
  }) async {
    final ref = id == null ? Refs.greetingsCol().doc() : Refs.greetingsCol().doc(id);
    await ref.set({
      'scope': scope,
      'apartmentId': scope == 'platform' ? null : apartmentId,
      'season': season,
      'title': title,
      'message': message,
      'imageId': imageId,
      'audioId': audioId,
      'startsAt': Timestamp.fromDate(startsAt),
      'endsAt': Timestamp.fromDate(endsAt),
      'active': true,
      'createdById': by.id,
      'createdByName': by.displayName,
      if (id == null) 'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    if (push) {
      final q = scope == 'platform'
          ? Refs.usersCol()
          : Refs.usersCol().where('apartmentId', isEqualTo: apartmentId);
      final ids = (await q.get()).docs.where((d) => d.data()['active'] != false).map((d) => d.id);
      await const NotificationsRepo().send(
        userIds: ids,
        title: '${seasonEmoji(season)} $title',
        body: message,
        type: 'greeting',
        apartmentId: scope == 'platform' ? null : apartmentId,
        from: by,
      );
    }
    return ref.id;
  }

  Future<void> setActive(String id, bool active) =>
      Refs.greetingsCol().doc(id).update({'active': active, 'updatedAt': FieldValue.serverTimestamp()});

  Future<void> delete(String id) => Refs.greetingsCol().doc(id).delete();

  /// Bytes of an attachment by its id (image / song).
  Future<Uint8List?> file(String? attachmentId) async {
    if (attachmentId == null || attachmentId.isEmpty) return null;
    final d = await Refs.attachmentsCol().doc(attachmentId).get();
    final m = d.data();
    if (m == null) return null;
    return const AttachmentsRepo().load(AttachmentMeta.fromMap(m, d.id));
  }
}
