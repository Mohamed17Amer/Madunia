import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';
import '../models/app_user.dart';
import '../models/chat.dart';

class ChatRepo {
  const ChatRepo();

  static String aptChatId(String aptId) => 'apt_$aptId';
  static String directId(String a, String b) {
    final l = [a, b]..sort();
    return 'dm_${l[0]}_${l[1]}';
  }

  /// Every chat I'm in, newest first (sorted here: no index needed).
  Stream<List<Chat>> watchMine(String uid) => Refs.chatsCol()
      .where('members', arrayContains: uid)
      .snapshots()
      .map((s) {
        final list = s.docs.map((d) => Chat.fromMap(d.data(), d.id)).toList();
        list.sort((a, b) => (b.lastAt ?? DateTime(2000)).compareTo(a.lastAt ?? DateTime(2000)));
        return list;
      });

  Stream<Chat?> watch(String id) =>
      Refs.chat(id).snapshots().map((d) => d.exists ? Chat.fromMap(d.data()!, d.id) : null);

  Stream<List<ChatMessage>> messages(String chatId, {int limit = 300}) => Refs.messagesCol(chatId)
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .snapshots()
      .map((s) => s.docs.map((d) => ChatMessage.fromMap(d.data(), d.id)).toList());

  /// Apartment group: everyone living there; the manager too unless he is
  /// "manager only" (doesn't live there).
  Future<void> syncApartmentChat({required String aptId, required String aptName, required List<AppUser> people, String? managerId}) async {
    final members = people
        .where((u) => u.active && u.livesHere)
        .map((u) => u.id)
        .toList()
      ..sort();
    final ref = Refs.chat(aptChatId(aptId));
    final snap = await ref.get();
    final old = snap.exists ? (F.strList(snap.data()!['members'])..sort()) : <String>[];
    if (snap.exists && old.join(',') == members.join(',') && F.str(snap.data()!['name']) == aptName) return;
    await ref.set({
      'type': 'apt',
      'apartmentId': aptId,
      'name': aptName,
      'members': members,
      if (managerId != null) 'admins': [managerId],
      if (!snap.exists) 'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<String> openDirect(AppUser me, AppUser other) async {
    final id = directId(me.id, other.id);
    await Refs.chat(id).set({
      'type': 'direct',
      'members': [me.id, other.id],
      'names': {me.id: me.displayName, other.id: other.displayName},
      'apartmentId': me.apartmentId,
    }, SetOptions(merge: true));
    return id;
  }

  Future<String> createRoom(AppUser me, {required String name, required List<String> members, int? color}) async {
    final ref = Refs.chatsCol().doc();
    await ref.set({
      'type': 'room',
      'name': name.trim(),
      'members': {...members, me.id}.toList(),
      'admins': [me.id],
      'apartmentId': me.apartmentId,
      'color': color,
      'createdById': me.id,
      'createdAt': FieldValue.serverTimestamp(),
      'lastAt': FieldValue.serverTimestamp(),
      'lastText': '',
      'lastFromId': '',
    });
    return ref.id;
  }

  Future<void> updateRoom(String id, {String? name, List<String>? members}) => Refs.chat(id).set({
    'name': ?name,
    'members': ?members,
  }, SetOptions(merge: true));

  Future<void> leave(String chatId, String uid) =>
      Refs.chat(chatId).update({'members': FieldValue.arrayRemove([uid])});

  Future<void> deleteRoom(String chatId) async {
    final msgs = await Refs.messagesCol(chatId).limit(400).get();
    final b = Refs.db.batch();
    for (final d in msgs.docs) {
      b.delete(d.reference);
    }
    b.delete(Refs.chat(chatId));
    await b.commit();
  }

  Future<void> send(
    String chatId,
    AppUser me, {
    String type = 'text',
    String text = '',
    String? attachmentId,
    String fileName = '',
    String mime = '',
    int durationMs = 0,
    String? replyToText,
    required String preview,
  }) async {
    final b = Refs.db.batch();
    b.set(Refs.messagesCol(chatId).doc(), {
      'fromId': me.id,
      'fromName': me.displayName,
      'type': type,
      'text': text,
      'attachmentId': ?attachmentId,
      'fileName': fileName,
      'mime': mime,
      'durationMs': durationMs,
      'replyToText': ?replyToText,
      'createdAt': FieldValue.serverTimestamp(),
    });
    b.set(Refs.chat(chatId), {
      'lastText': preview,
      'lastFromId': me.id,
      'lastAt': FieldValue.serverTimestamp(),
      'readAt': {me.id: FieldValue.serverTimestamp()},
    }, SetOptions(merge: true));
    await b.commit();
  }

  Future<void> markRead(String chatId, String uid) => Refs.chat(chatId).set({
    'readAt': {uid: FieldValue.serverTimestamp()},
  }, SetOptions(merge: true));

  Future<void> deleteMessage(String chatId, String msgId) =>
      Refs.messagesCol(chatId).doc(msgId).update({'deleted': true, 'text': '', 'attachmentId': null});

  // ---- stories ----

  Stream<List<Story>> stories(String aptId) => Refs.storiesCol()
      .where('apartmentId', isEqualTo: aptId)
      .snapshots()
      .map((s) {
        final list = s.docs.map((d) => Story.fromMap(d.data(), d.id)).toList();
        list.sort((a, b) => (a.createdAt ?? DateTime.now()).compareTo(b.createdAt ?? DateTime.now()));
        return list;
      });

  Future<void> addStory({
    required AppUser me,
    required String aptId,
    String? chatId,
    String text = '',
    int color = 0xFF2F6F5E,
    String? attachmentId,
    required bool needsApproval,
  }) => Refs.storiesCol().add({
    'apartmentId': aptId,
    'chatId': ?chatId,
    'byId': me.id,
    'byName': me.displayName,
    'text': text,
    'color': color,
    'attachmentId': ?attachmentId,
    'status': needsApproval ? 'pending' : 'approved',
    'createdAt': FieldValue.serverTimestamp(),
    'expiresAt': Timestamp.fromDate(DateTime.now().add(const Duration(hours: 24))),
    'viewers': <String>[],
  });

  Future<void> setStoryStatus(String id, String status) => Refs.storiesCol().doc(id).update({
    'status': status,
    // approval restarts the 24 hours
    if (status == 'approved') 'expiresAt': Timestamp.fromDate(DateTime.now().add(const Duration(hours: 24))),
  });

  Future<void> viewStory(String id, String uid) =>
      Refs.storiesCol().doc(id).update({'viewers': FieldValue.arrayUnion([uid])});

  Future<void> deleteStory(String id) => Refs.storiesCol().doc(id).delete();
}
