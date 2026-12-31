import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/fast.dart';
import '../firebase/refs.dart';
import '../models/app_user.dart';
import '../models/bill_item.dart';
import '../models/subscription.dart';
import 'subs_repo.dart';

class UsersRepo {
  const UsersRepo();

  static String normalize(String username) => username.trim();
  static String lower(String username) => username.trim().toLowerCase();

  /// Login by username only. Exact match first (v1 behaviour), then
  /// case-insensitive through `uniqueNameLower` (set on v2 / migrated users).
  Future<AppUser?> findByUsername(String username) async {
    final name = normalize(username);
    if (name.isEmpty) return null;
    var q = await Fast.query(Refs.usersCol().where('uniqueName', isEqualTo: name).limit(1));
    if (q.docs.isEmpty) {
      q = await Fast.query(Refs.usersCol().where('uniqueNameLower', isEqualTo: lower(name)).limit(1));
    }
    if (q.docs.isEmpty) return null;
    final d = q.docs.first;
    return AppUser.fromMap(d.data(), d.id);
  }

  Future<bool> isTaken(String username, {String? exceptId}) async {
    final name = normalize(username);
    final r = await Future.wait([
      Fast.query(Refs.usersCol().where('uniqueName', isEqualTo: name).limit(2)),
      Fast.query(Refs.usersCol().where('uniqueNameLower', isEqualTo: lower(name)).limit(2)),
    ]);
    final a = r[0], b = r[1];
    final ids = {...a.docs.map((d) => d.id), ...b.docs.map((d) => d.id)};
    ids.remove(exceptId);
    return ids.isNotEmpty;
  }

  Future<AppUser?> byId(String id) async {
    final d = await Fast.doc(Refs.user(id));
    final data = d.data();
    if (!d.exists || data == null) return null;
    return AppUser.fromMap(data, d.id);
  }

  Stream<AppUser?> watch(String id) => Refs.user(id).snapshots().map((d) {
    final data = d.data();
    if (!d.exists || data == null) return null;
    return AppUser.fromMap(data, d.id);
  });

  Stream<List<AppUser>> watchApartment(String apartmentId) {
    return Refs.usersCol()
        .where('apartmentId', isEqualTo: apartmentId)
        .snapshots()
        .map((s) {
          final list =
              s.docs.map((d) => AppUser.fromMap(d.data(), d.id)).toList();
          list.sort((a, b) => a.displayName.compareTo(b.displayName));
          return list;
        });
  }

  Stream<List<AppUser>> watchAll() {
    return Refs.usersCol().snapshots().map((s) {
      final list = s.docs.map((d) => AppUser.fromMap(d.data(), d.id)).toList();
      list.sort((a, b) => a.uniqueName.compareTo(b.uniqueName));
      return list;
    });
  }

  Stream<List<AppUser>> watchByRole(UserRole role) {
    return Refs.usersCol()
        .where('role', isEqualTo: role.key)
        .snapshots()
        .map((s) => s.docs.map((d) => AppUser.fromMap(d.data(), d.id)).toList());
  }

  /// Creates a user. v1 fields are always written so madunia_admin can read it.
  Future<String> create({
    required String username,
    String phoneNumber = '',
    String fullName = '',
    UserRole role = UserRole.resident,
    String? apartmentId,
    List<String> buildingIds = const [],
    String roomLabel = '',
  }) async {
    final name = normalize(username);
    if (name.isEmpty) throw ArgumentError('username');
    if (await isTaken(name)) throw const UsernameTaken();
    if (apartmentId != null && apartmentId.isNotEmpty) await _checkResidentLimit(apartmentId);
    // doc() + set() instead of add(): we get the id at once, and on a weak
    // network the write is kept locally instead of blocking the screen.
    final ref = Refs.usersCol().doc();
    await _localFirst(ref.set(newUserFields(
      username: name,
      phoneNumber: phoneNumber,
      fullName: fullName,
      role: role,
      apartmentId: apartmentId,
      buildingIds: buildingIds,
      roomLabel: roomLabel,
    )));
    return ref.id;
  }

  /// The apartment's plan may cap the number of residents (0 = no cap).
  Future<void> _checkResidentLimit(String apartmentId) async {
    try {
      final apt = await Refs.apartment(apartmentId).get();
      final sub = Subscription.fromMap(F.map(apt.data()?['sub']));
      if (!sub.required || sub.maxResidents <= 0) return;
      final count = await Refs.usersCol().where('apartmentId', isEqualTo: apartmentId).count().get();
      if ((count.count ?? 0) >= sub.maxResidents) throw const SubLimitReached();
    } on SubLimitReached {
      rethrow;
    } catch (_) {
      // offline / no count: do not block adding people
    }
  }

  /// Waits for the server a moment; after that the write stays queued on
  /// the device (Firestore uploads it when back online).
  static Future<void> _localFirst(Future<void> write) => Fast.commit(write);

  /// Fields of a new account (shared by [create] and batch setup).
  static Map<String, dynamic> newUserFields({
    required String username,
    String phoneNumber = '',
    String fullName = '',
    UserRole role = UserRole.resident,
    String? apartmentId,
    List<String> buildingIds = const [],
    String roomLabel = '',
    bool livesHere = true,
  }) => {
    'uniqueName': normalize(username),
    'uniqueNameLower': lower(username),
    'phoneNumber': phoneNumber.trim(),
    'totalDebitMoney': 0.0,
    'totalMoneyOwed': 0.0,
    'totalOwnedMoney': 0.0,
    'role': role.key,
    'apartmentId': apartmentId,
    'buildingIds': buildingIds,
    'fullName': fullName.trim(),
    'roomLabel': roomLabel.trim(),
    'active': true,
    if (!livesHere) 'livesHere': false,
    'createdAt': FieldValue.serverTimestamp(),
    // ID card is required for people added from v3 on (10 days to upload).
    'idRequired': true,
  };

  Future<void> update(String id, Map<String, dynamic> fields) async {
    final data = Map<String, dynamic>.from(fields);
    if (data.containsKey('uniqueName')) {
      final name = normalize(data['uniqueName'].toString());
      if (name.isEmpty) throw ArgumentError('username');
      if (await isTaken(name, exceptId: id)) throw const UsernameTaken();
      data['uniqueName'] = name;
      data['uniqueNameLower'] = lower(name);
    }
    data['updatedAt'] = FieldValue.serverTimestamp();
    await _localFirst(Refs.user(id).set(data, SetOptions(merge: true)));
  }

  /// Deletes the user and all of their bill lines (same as v1 deleteUser).
  Future<void> deleteHard(String id) async {
    final debit = await Refs.debitCol(id).get();
    final owned = await Refs.ownedCol(id).get();
    final refs = [
      ...debit.docs.map((d) => d.reference),
      ...owned.docs.map((d) => d.reference),
    ];
    for (var i = 0; i < refs.length; i += 400) {
      final batch = Refs.db.batch();
      for (final r in refs.skip(i).take(400)) {
        batch.delete(r);
      }
      await batch.commit();
    }
    await Refs.user(id).delete();
  }

  /// Recomputes the three v1 total fields from the user's lines.
  ///
  /// totalDebitMoney  = sum of all debit lines (except cancelled) — v1 meaning
  /// totalMoneyOwed   = what is still unpaid (supports partial payments)
  /// totalOwnedMoney  = credits not yet settled
  Future<void> recalcTotals(String userId) async {
    final debit = await Refs.debitCol(userId).get();
    final owned = await Refs.ownedCol(userId).get();
    double total = 0, owedSum = 0, credit = 0;
    for (final d in debit.docs) {
      final it = BillItem.fromMap(d.data(), d.id, userId);
      if (it.isCancelled) continue;
      total += it.recordMoneyValue;
      owedSum += it.remaining;
    }
    for (final d in owned.docs) {
      final it = BillItem.fromMap(d.data(), d.id, userId);
      if (it.isCancelled || it.isPaid) continue;
      credit += it.recordMoneyValue - it.paidAmount;
    }
    await Refs.user(userId).update({
      'totalDebitMoney': _r(total),
      'totalMoneyOwed': _r(owedSum),
      'totalOwnedMoney': _r(credit),
    });
  }

  static double _r(double v) => (v * 100).roundToDouble() / 100;
}

class UsernameTaken implements Exception {
  const UsernameTaken();
  @override
  String toString() => 'username_taken';
}
