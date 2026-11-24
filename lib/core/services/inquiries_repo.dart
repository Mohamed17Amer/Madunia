import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';
import '../models/app_user.dart';
import '../models/inquiry.dart';
import 'activity_repo.dart';
import 'notifications_repo.dart';

/// Residents ask about a bill line, a maintenance request, a payment or
/// anything; the manager answers in the same thread.
class InquiriesRepo {
  const InquiriesRepo();
  static const _activity = ActivityRepo();
  static const _notify = NotificationsRepo();

  static List<Inquiry> _sorted(QuerySnapshot<Map<String, dynamic>> s) {
    final list = s.docs.map((d) => Inquiry.fromMap(d.data(), d.id)).toList();
    int rank(Inquiry i) => i.isOpen ? 0 : (i.isClosed ? 2 : 1);
    list.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      return (b.updatedAt ?? b.createdAt ?? DateTime(2000))
          .compareTo(a.updatedAt ?? a.createdAt ?? DateTime(2000));
    });
    return list;
  }

  /// All of the apartment (manager) or only one resident's.
  Stream<List<Inquiry>> watch(String apartmentId, {String? userId}) {
    Query<Map<String, dynamic>> q = Refs.inquiriesCol(apartmentId);
    if (userId != null) q = q.where('userId', isEqualTo: userId);
    return q.snapshots().map(_sorted);
  }

  Stream<Inquiry?> watchOne(String apartmentId, String id) =>
      Refs.inquiriesCol(apartmentId).doc(id).snapshots().map((d) {
        final data = d.data();
        return data == null ? null : Inquiry.fromMap(data, d.id);
      });

  Future<String> create({
    required String apartmentId,
    required AppUser by,
    required String topic,
    required String subject,
    required String text,
    String? refId,
    String refTitle = '',
    String? managerId,
  }) async {
    final msg = InquiryMessage(byId: by.id, byName: by.displayName, text: text.trim());
    final ref = await Refs.inquiriesCol(apartmentId).add({
      'userId': by.id,
      'userName': by.displayName,
      'topic': topic,
      'subject': subject.trim(),
      'refId': refId,
      'refTitle': refTitle,
      'status': InquiryStatus.open,
      'messages': [msg.toMap()],
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await _activity.log(apartmentId, by, 'inquiry_added', subject.trim());
    if (managerId != null) {
      await _notify.send(
        userIds: [managerId],
        title: 'استفسار جديد من ${by.displayName}',
        body: subject.trim(),
        type: 'inquiry',
        apartmentId: apartmentId,
        from: by,
      );
    }
    return ref.id;
  }

  Future<void> reply({
    required String apartmentId,
    required Inquiry inquiry,
    required AppUser by,
    required String text,
    required bool asManager,
    String? managerId,
  }) async {
    final msg = InquiryMessage(
      byId: by.id,
      byName: by.displayName,
      text: text.trim(),
      fromManager: asManager,
    );
    await Refs.inquiriesCol(apartmentId).doc(inquiry.id).update({
      'messages': FieldValue.arrayUnion([msg.toMap()]),
      'status': asManager ? InquiryStatus.answered : InquiryStatus.open,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    final to = asManager ? inquiry.userId : managerId;
    if (to != null && to != by.id) {
      await _notify.send(
        userIds: [to],
        title: asManager ? 'رد على استفسارك' : 'رد جديد على استفسار',
        body: '${inquiry.subject}: ${text.trim()}',
        type: 'inquiry',
        apartmentId: apartmentId,
        from: by,
      );
    }
  }

  Future<void> setStatus({
    required String apartmentId,
    required Inquiry inquiry,
    required AppUser by,
    required String status,
  }) async {
    await Refs.inquiriesCol(apartmentId).doc(inquiry.id).update({
      'status': status,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await _activity.log(
      apartmentId,
      by,
      status == InquiryStatus.closed ? 'inquiry_closed' : 'inquiry_reopened',
      inquiry.subject,
    );
  }

  Future<void> delete(String apartmentId, Inquiry inquiry) =>
      Refs.inquiriesCol(apartmentId).doc(inquiry.id).delete();
}
