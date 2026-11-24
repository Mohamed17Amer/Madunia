import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';
import '../models/apartment.dart';
import '../models/app_user.dart';
import '../utils/dates.dart';

class PlatformStats {
  final int users;
  final int buildings;
  final int apartments;
  final double totalOwed;
  const PlatformStats(this.users, this.buildings, this.apartments, this.totalOwed);
}

class MigrationReport {
  int usersLinked = 0;
  int usernamesIndexed = 0;
  int templatesLinked = 0;
  bool apartmentCreated = false;
  @override
  String toString() =>
      'users=$usersLinked, usernames=$usernamesIndexed, templates=$templatesLinked, apartment=$apartmentCreated';
}

/// Platform owner tools + the one-time, additive v1 → v2 migration.
class PlatformRepo {
  const PlatformRepo();

  Future<bool> hasPlatformOwner() async {
    final q = await Refs.usersCol()
        .where('role', isEqualTo: UserRole.platformOwner.key)
        .limit(1)
        .get();
    return q.docs.isNotEmpty;
  }

  Future<PlatformStats> stats() async {
    final users = await Refs.usersCol().get();
    final b = await Refs.buildingsCol().get();
    final a = await Refs.apartmentsCol().get();
    double owed = 0;
    var nUsers = 0;
    for (final d in users.docs) {
      final u = AppUser.fromMap(d.data(), d.id);
      if (u.isDemo) continue; // guest trials are not real data
      nUsers++;
      owed += u.totalMoneyOwed;
    }
    final nApts = a.docs.where((d) => d.data()['isDemo'] != true).length;
    return PlatformStats(nUsers, b.size, nApts, owed);
  }

  /// Additive only: it never deletes or renames anything.
  /// - users without `apartmentId` → legacy apartment
  /// - users without `uniqueNameLower` → filled (case-insensitive login)
  /// - `monthlyDebits` without `apartmentId` → legacy apartment, and
  ///   `lastRunMonth` copied from v1 `system/monthly_execution` so this month
  ///   is not posted twice.
  Future<MigrationReport> migrateLegacy() async {
    final r = MigrationReport();
    final apt = await Refs.apartment(Refs.legacyApartmentId).get();
    if (!apt.exists) {
      await Refs.apartment(Refs.legacyApartmentId).set({
        'name': 'الشقة الأساسية',
        'buildingId': null,
        'dueDay': 5,
        'rules': Apartment.defaultRules,
        'shareLedgerWithResidents': true,
        'residentsSeeEachOther': false,
        'autoIncomeOnConfirm': true,
        'payment': const PaymentInfo().toMap(),
        'createdAt': FieldValue.serverTimestamp(),
        'migratedFromV1': true,
      });
      r.apartmentCreated = true;
    }

    final users = await Refs.usersCol().get();
    var batch = Refs.db.batch();
    var n = 0;
    Future<void> flush() async {
      if (n > 0) await batch.commit();
      batch = Refs.db.batch();
      n = 0;
    }

    for (final d in users.docs) {
      final m = d.data();
      final upd = <String, dynamic>{};
      if (m['apartmentId'] == null) {
        upd['apartmentId'] = Refs.legacyApartmentId;
        r.usersLinked++;
      }
      if (m['uniqueNameLower'] == null && m['uniqueName'] != null) {
        upd['uniqueNameLower'] = m['uniqueName'].toString().trim().toLowerCase();
        r.usernamesIndexed++;
      }
      if (m['role'] == null) upd['role'] = UserRole.resident.key;
      if (upd.isNotEmpty) {
        batch.update(d.reference, upd);
        n++;
        if (n >= 400) await flush();
      }
    }
    await flush();

    String? lastRun;
    final sys = await Refs.db.collection(Refs.system).doc('monthly_execution').get();
    final last = F.date(sys.data()?['lastExecution']);
    if (last != null) lastRun = Dates.ym(last);

    final tpls = await Refs.templatesCol().get();
    for (final d in tpls.docs) {
      if (d.data()['apartmentId'] != null) continue;
      await d.reference.update({
        'apartmentId': Refs.legacyApartmentId,
        'lastRunMonth': ?lastRun,
      });
      r.templatesLinked++;
    }

    await Refs.platformConfig().set({
      'migratedAt': FieldValue.serverTimestamp(),
      'migrationReport': r.toString(),
    }, SetOptions(merge: true));
    return r;
  }

  /// Full backup of the data as JSON (read only, changes nothing).
  /// File contents (attachment chunks) are not included, only their info.
  Future<Uint8List> exportJson() async {
    Object? clean(Object? v) {
      if (v is Timestamp) return v.toDate().toUtc().toIso8601String();
      if (v is DocumentReference) return v.path;
      if (v is GeoPoint) return {'lat': v.latitude, 'lng': v.longitude};
      if (v is Blob) return base64Encode(v.bytes);
      if (v is Map) return v.map((k, e) => MapEntry(k.toString(), clean(e)));
      if (v is List) return v.map(clean).toList();
      return v;
    }

    Future<Map<String, Object?>> col(
      CollectionReference<Map<String, dynamic>> ref, {
      List<String> subs = const [],
    }) async {
      final out = <String, Object?>{};
      final snap = await ref.get();
      for (final d in snap.docs) {
        final m = Map<String, Object?>.from(clean(d.data()) as Map);
        for (final sub in subs) {
          m['__$sub'] = await col(d.reference.collection(sub));
        }
        out[d.id] = m;
      }
      return out;
    }

    final data = <String, Object?>{
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'app': 'madunia-v2',
      Refs.users: await col(Refs.usersCol(), subs: const [Refs.debitItems, Refs.ownedItems]),
      Refs.monthlyDebits: await col(Refs.templatesCol()),
      Refs.system: await col(Refs.db.collection(Refs.system)),
      Refs.buildings: await col(Refs.buildingsCol()),
      Refs.apartments: await col(
        Refs.apartmentsCol(),
        subs: const [Refs.ledger, Refs.maintenance, Refs.paymentClaims, Refs.activity],
      ),
      Refs.notifications: await col(Refs.notificationsCol()),
      Refs.attachments: await col(Refs.attachmentsCol()),
      Refs.platform: await col(Refs.db.collection(Refs.platform)),
    };
    return Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent(' ').convert(data)));
  }
}
