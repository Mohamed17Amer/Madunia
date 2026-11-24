import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';
import '../models/app_user.dart';
import '../models/records.dart';

/// Append-only "who did what" per apartment. Failures never block the action.
class ActivityRepo {
  const ActivityRepo();

  Future<void> log(
    String? apartmentId,
    AppUser actor,
    String action, [
    String details = '',
  ]) async {
    if (apartmentId == null || apartmentId.isEmpty) return;
    try {
      await Refs.activityCol(apartmentId).add({
        'actorId': actor.id,
        'actorName': actor.displayName,
        'action': action,
        'details': details,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // Logging is best-effort.
    }
  }

  Stream<List<ActivityEntry>> watch(String apartmentId, {int limit = 200}) {
    return Refs.activityCol(apartmentId)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((s) => s.docs
            .map((d) => ActivityEntry.fromMap(d.data(), d.id))
            .toList());
  }
}
