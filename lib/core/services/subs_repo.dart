import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/fast.dart';
import '../firebase/refs.dart';
import '../models/app_user.dart';
import '../models/subscription.dart';

/// Plans, subscriptions, payments and renewal requests.
/// Everything that changes a subscription is for the platform owner only
/// (Firestore rules check it); customers can only read and send requests.
class SubsRepo {
  const SubsRepo();

  static final _db = FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get _plans => _db.collection('plans');
  static CollectionReference<Map<String, dynamic>> get _payments => _db.collection('subPayments');
  static CollectionReference<Map<String, dynamic>> get _requests => _db.collection('subRequests');
  static DocumentReference<Map<String, dynamic>> get _settings => _db.collection(Refs.platform).doc('subscriptions');

  static DocumentReference<Map<String, dynamic>> target(String type, String id) =>
      type == 'building' ? Refs.buildingsCol().doc(id) : Refs.apartment(id);

  // ---------- plans ----------
  Stream<List<SubPlan>> watchPlans({String? scope, bool activeOnly = false}) => _plans.snapshots().map((s) {
    final list = s.docs.map((d) => SubPlan.fromMap(d.data(), d.id))
        .where((p) => (scope == null || p.scope == scope) && (!activeOnly || p.active))
        .toList()
      ..sort((a, b) => a.order != b.order ? a.order.compareTo(b.order) : a.price.compareTo(b.price));
    return list;
  });

  Future<void> savePlan(SubPlan p) =>
      Fast.commit((p.id.isEmpty ? _plans.doc() : _plans.doc(p.id)).set(p.toMap(), SetOptions(merge: true)));

  Future<void> deletePlan(String id) => Fast.commit(_plans.doc(id).delete());

  // ---------- settings ----------
  Stream<SubSettings> watchSettings() =>
      _settings.snapshots().map((d) => SubSettings.fromMap(d.data() ?? const {}));

  Future<void> saveSettings(SubSettings s) => Fast.commit(_settings.set(s.toMap(), SetOptions(merge: true)));

  // ---------- one subscription ----------
  Future<void> _setSub(String type, String id, AppUser actor, Map<String, dynamic> data) => Fast.commit(
    target(type, id).set({
      'sub': {...data, 'updatedAt': FieldValue.serverTimestamp(), 'updatedByName': actor.displayName},
    }, SetOptions(merge: true)),
  );

  /// Starts asking this place for a subscription, with [trialDays] free days first.
  Future<void> require(String type, String id, AppUser actor, {required int trialDays, required int graceDays}) =>
      _setSub(type, id, actor, {
        'required': true,
        'graceDays': graceDays,
        'trialEndsAt': trialDays > 0 ? Timestamp.fromDate(DateTime.now().add(Duration(days: trialDays))) : null,
      });

  /// Back to free / no subscription needed.
  Future<void> exempt(String type, String id, AppUser actor) => _setSub(type, id, actor, {'required': false});

  Future<void> setTrial(String type, String id, AppUser actor, int days) => _setSub(type, id, actor, {
    'trialEndsAt': Timestamp.fromDate(DateTime.now().add(Duration(days: days))),
  });

  /// Activates / renews [plan] for [months]. A renewal starts where the current
  /// paid period ends (nothing is lost by renewing early). The payment is recorded.
  Future<DateTime> activate({
    required String type,
    required String id,
    required String name,
    required AppUser actor,
    required Subscription current,
    required SubPlan plan,
    required int months,
    required double amount,
    required String method,
    String note = '',
  }) async {
    final now = DateTime.now();
    final from = current.endsAt != null && current.endsAt!.isAfter(now) ? current.endsAt! : now;
    final to = DateTime(from.year, from.month + months, from.day, from.hour, from.minute);
    final b = _db.batch()
      ..set(target(type, id), {
        'sub': {
          'required': true,
          'planId': plan.id,
          'planName': plan.name,
          'startsAt': Timestamp.fromDate(current.endsAt != null && current.endsAt!.isAfter(now) ? (current.startsAt ?? now) : now),
          'endsAt': Timestamp.fromDate(to),
          'maxResidents': plan.maxResidents,
          'maxApartments': plan.maxApartments,
          'planPrice': plan.price,
          'planMonths': plan.months,
          if (note.trim().isNotEmpty) 'note': note.trim(),
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedByName': actor.displayName,
        },
      }, SetOptions(merge: true))
      ..set(_payments.doc(), {
        'targetType': type,
        'targetId': id,
        'targetName': name,
        'planId': plan.id,
        'planName': plan.name,
        'amount': amount,
        'method': method,
        'months': months,
        'from': Timestamp.fromDate(from),
        'to': Timestamp.fromDate(to),
        'note': note.trim(),
        'byId': actor.id,
        'byName': actor.displayName,
        'createdAt': FieldValue.serverTimestamp(),
      });
    await Fast.commit(b.commit());
    return to;
  }

  /// Ends the paid period now (and the trial); grace still applies.
  Future<void> stop(String type, String id, AppUser actor) => _setSub(type, id, actor, {
    'endsAt': Timestamp.fromDate(DateTime.now()),
    'trialEndsAt': null,
  });

  Future<void> setGrace(String type, String id, AppUser actor, int days) =>
      _setSub(type, id, actor, {'graceDays': days});

  Stream<List<SubPayment>> watchPayments({String? targetId}) {
    Query<Map<String, dynamic>> q = _payments;
    if (targetId != null) q = q.where('targetId', isEqualTo: targetId);
    return q.snapshots().map((s) => s.docs.map((d) => SubPayment.fromMap(d.data(), d.id)).toList()
      ..sort((a, b) => (b.createdAt ?? DateTime(2100)).compareTo(a.createdAt ?? DateTime(2100))));
  }

  // ---------- requests ----------
  Future<void> request({
    required String type,
    required String id,
    required String name,
    required AppUser me,
    String planId = '',
    String planName = '',
    String message = '',
  }) => Fast.commit(_requests.add({
    'targetType': type,
    'targetId': id,
    'targetName': name,
    'requesterId': me.id,
    'requesterName': me.displayName,
    'phone': me.phoneNumber,
    'planId': planId,
    'planName': planName,
    'message': message.trim(),
    'done': false,
    'createdAt': FieldValue.serverTimestamp(),
  }));

  Stream<List<SubRequest>> watchRequests({bool openOnly = true}) => _requests.snapshots().map((s) {
    final list = s.docs.map((d) => SubRequest.fromMap(d.data(), d.id)).where((r) => !openOnly || !r.done).toList()
      ..sort((a, b) => (b.createdAt ?? DateTime(2100)).compareTo(a.createdAt ?? DateTime(2100)));
    return list;
  });

  Future<void> closeRequest(String id) => Fast.commit(_requests.doc(id).set({'done': true}, SetOptions(merge: true)));
}

/// Thrown when an apartment's plan does not allow more residents.
class SubLimitReached implements Exception {
  const SubLimitReached();
  @override
  String toString() => 'sub_limit_residents';
}
