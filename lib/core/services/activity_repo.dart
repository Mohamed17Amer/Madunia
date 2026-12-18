import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/fast.dart';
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
    // Best-effort and never awaited: a log line must not hold up the action
    // (on a weak network `await add()` waits for the server).
    Fast.bg(Refs.activityCol(apartmentId).doc().set(entry(actor, action, details)));
  }

  static Map<String, dynamic> entry(AppUser actor, String action, String details) => {
    'actorId': actor.id,
    'actorName': actor.displayName,
    'action': action,
    'details': details,
    'createdAt': FieldValue.serverTimestamp(),
  };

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
