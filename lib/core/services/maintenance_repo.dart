import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';
import '../models/app_user.dart';
import '../models/records.dart';
import 'activity_repo.dart';
import 'notifications_repo.dart';

class MaintenanceRepo {
  const MaintenanceRepo();
  static const _activity = ActivityRepo();
  static const _notify = NotificationsRepo();

  Stream<List<MaintenanceRequest>> watch(String apartmentId) {
    return Refs.maintenanceCol(apartmentId).snapshots().map((s) {
      final list = s.docs
          .map((d) => MaintenanceRequest.fromMap(d.data(), d.id))
          .toList();
      list.sort((a, b) {
        if (a.isClosed != b.isClosed) return a.isClosed ? 1 : -1;
        return (b.createdAt ?? DateTime(2100))
            .compareTo(a.createdAt ?? DateTime(2100));
      });
      return list;
    });
  }

  Stream<MaintenanceRequest?> watchOne(String apartmentId, String id) =>
      Refs.maintenanceCol(apartmentId).doc(id).snapshots().map((d) {
        final data = d.data();
        return data == null ? null : MaintenanceRequest.fromMap(data, d.id);
      });

  Future<String> create({
    required String apartmentId,
    required AppUser actor,
    required String title,
    required String description,
    required String place,
    required String priority,
    String? managerId,
  }) async {
    final ref = await Refs.maintenanceCol(apartmentId).add({
      'title': title.trim(),
      'description': description.trim(),
      'place': place.trim(),
      'priority': priority,
      'status': MaintenanceStatus.open,
      'createdById': actor.id,
      'createdByName': actor.displayName,
      'cost': 0.0,
      'updates': [
        MaintenanceUpdate(
          text: 'تم فتح الطلب',
          byName: actor.displayName,
          status: MaintenanceStatus.open,
          at: DateTime.now(),
        ).toMap(),
      ],
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await _activity.log(apartmentId, actor, 'maintenance_opened', title);
    if (managerId != null) {
      await _notify.send(
        userIds: [managerId],
        title: priority == 'urgent' ? 'طلب صيانة عاجل' : 'طلب صيانة جديد',
        body: '${actor.displayName}: $title',
        type: 'maintenance',
        apartmentId: apartmentId,
        from: actor,
      );
    }
    return ref.id;
  }

  Future<void> edit(
    String apartmentId,
    AppUser actor,
    String id,
    Map<String, dynamic> fields,
  ) async {
    await Refs.maintenanceCol(apartmentId).doc(id).update({
      ...fields,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await _activity.log(apartmentId, actor, 'maintenance_edited', '${fields['title'] ?? id}');
  }

  Future<void> addUpdate({
    required String apartmentId,
    required AppUser actor,
    required MaintenanceRequest req,
    required String status,
    String text = '',
    double? cost,
  }) async {
    final upd = MaintenanceUpdate(
      text: text.trim().isEmpty ? _statusText(status) : text.trim(),
      byName: actor.displayName,
      status: status,
      at: DateTime.now(),
    );
    await Refs.maintenanceCol(apartmentId).doc(req.id).update({
      'status': status,
      if (cost != null) 'cost': cost,
      'updates': FieldValue.arrayUnion([upd.toMap()]),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await _activity.log(apartmentId, actor, 'maintenance_update', '${req.title}: ${upd.text}');
    await _notify.send(
      userIds: [req.createdById],
      title: 'تحديث على طلب الصيانة',
      body: '${req.title}: ${upd.text}',
      type: 'maintenance',
      apartmentId: apartmentId,
      from: actor,
    );
  }

  Future<void> delete(String apartmentId, AppUser actor, MaintenanceRequest r) async {
    await Refs.maintenanceCol(apartmentId).doc(r.id).delete();
    await _activity.log(apartmentId, actor, 'maintenance_deleted', r.title);
  }

  static String _statusText(String s) => switch (s) {
    MaintenanceStatus.inProgress => 'جاري التنفيذ',
    MaintenanceStatus.done => 'تم الإصلاح',
    MaintenanceStatus.rejected => 'اترفض الطلب',
    _ => 'اتفتح تاني',
  };
}
