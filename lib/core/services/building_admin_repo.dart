import 'package:cloud_firestore/cloud_firestore.dart';

import '../building/building_math.dart';
import '../firebase/fast.dart';
import '../firebase/refs.dart';
import '../models/building_admin.dart';

/// Owner mode data under `buildings/{id}/…`. Writes never wait for the
/// network (saved on the phone first, synced by Firestore).
class BuildingAdminRepo {
  final String buildingId;
  const BuildingAdminRepo(this.buildingId);

  DocumentReference<Map<String, dynamic>> get _b => Refs.buildingsCol().doc(buildingId);
  CollectionReference<Map<String, dynamic>> _c(String name) => _b.collection(name);

  Stream<List<T>> _watch<T>(String col, T Function(Map<String, dynamic>, String) from) =>
      _c(col).snapshots().map((s) => s.docs.map((d) => from(d.data(), d.id)).toList());

  // ---------- units ----------
  Stream<Map<String, UnitInfo>> watchUnits() =>
      _c('units').snapshots().map((s) => {for (final d in s.docs) d.id: UnitInfo.fromMap(d.data(), d.id)});
  Future<void> saveUnit(UnitInfo u) => Fast.commit(_c('units').doc(u.aptId).set(u.toMap(), SetOptions(merge: true)));

  // ---------- leases & rents ----------
  Stream<List<Lease>> watchLeases() => _watch('leases', Lease.fromMap).map((l) => l..sort((a, b) => a.aptName.compareTo(b.aptName)));
  Stream<List<RentBill>> watchRents() => _watch('rents', RentBill.fromMap).map((l) => l..sort((a, b) => b.month.compareTo(a.month)));
  Stream<List<RentBill>> watchRentsOf(String leaseId) => _c('rents')
      .where('leaseId', isEqualTo: leaseId)
      .snapshots()
      .map((s) => s.docs.map((d) => RentBill.fromMap(d.data(), d.id)).toList()..sort((a, b) => b.month.compareTo(a.month)));
  Stream<Lease?> watchLease(String id) =>
      _c('leases').doc(id).snapshots().map((d) => d.exists && d.data() != null ? Lease.fromMap(d.data()!, d.id) : null);

  /// Saves the lease; links / unlinks the tenant account ("My rent").
  Future<String> saveLease(Lease l, {String? oldTenantUserId}) async {
    final ref = l.id.isEmpty ? _c('leases').doc() : _c('leases').doc(l.id);
    final b = Refs.db.batch()..set(ref, l.toMap(), SetOptions(merge: true));
    if (oldTenantUserId != null && oldTenantUserId.isNotEmpty && oldTenantUserId != l.tenantUserId) {
      b.set(Refs.user(oldTenantUserId), {'rentRef': ''}, SetOptions(merge: true));
    }
    final t = l.tenantUserId;
    if (t != null && t.isNotEmpty) {
      b.set(Refs.user(t), {'rentRef': l.active ? '$buildingId/${ref.id}' : ''}, SetOptions(merge: true));
    }
    b.set(_c('units').doc(l.aptId), {'occupancy': l.active ? 'tenant' : 'vacant'}, SetOptions(merge: true));
    await Fast.commit(b.commit());
    return ref.id;
  }

  Future<void> deleteLease(Lease l) async {
    final b = Refs.db.batch()..delete(_c('leases').doc(l.id));
    final t = l.tenantUserId;
    if (t != null && t.isNotEmpty) b.set(Refs.user(t), {'rentRef': ''}, SetOptions(merge: true));
    await Fast.commit(b.commit());
  }

  /// Creates the monthly rent bills that are due but missing (idempotent).
  Future<int> ensureRents(List<Lease> leases, List<RentBill> rents, DateTime now) async {
    final have = rents.map((r) => r.id).toSet();
    final missing = [for (final l in leases) ...BMath.missingRents(l, have, now)];
    if (missing.isEmpty) return 0;
    for (var i = 0; i < missing.length; i += 400) {
      final b = Refs.db.batch();
      for (final r in missing.skip(i).take(400)) {
        b.set(_c('rents').doc(r.id), r.toMap(), SetOptions(merge: true));
      }
      await Fast.commit(b.commit());
    }
    return missing.length;
  }

  Future<void> payRent(RentBill r, double amount, String method, DateTime at) => Fast.commit(_c('rents').doc(r.id).set({
    'paid': BMath.round2(r.paid + amount),
    'method': method,
    'paidAt': Timestamp.fromDate(at),
  }, SetOptions(merge: true)));

  Future<void> resetRent(RentBill r) =>
      Fast.commit(_c('rents').doc(r.id).set({'paid': 0, 'paidAt': null, 'method': ''}, SetOptions(merge: true)));

  // ---------- shared costs & fees ----------
  Stream<List<CommonExpense>> watchExpenses() =>
      _watch('expenses', CommonExpense.fromMap).map((l) => l..sort((a, b) => b.date.compareTo(a.date)));
  Future<void> saveExpense(CommonExpense e) =>
      Fast.commit((e.id.isEmpty ? _c('expenses').doc() : _c('expenses').doc(e.id)).set(e.toMap(), SetOptions(merge: true)));
  Future<void> deleteExpense(String id) => Fast.commit(_c('expenses').doc(id).delete());

  Stream<Map<String, MonthFees>> watchFees() =>
      _c('fees').snapshots().map((s) => {for (final d in s.docs) d.id: MonthFees.fromMap(d.data(), d.id)});
  Future<void> saveFees(MonthFees f) => Fast.commit(_c('fees').doc(f.month).set(f.toMap()));
  Future<void> payFee(MonthFees f, String aptId, bool paid) {
    final it = f.items[aptId];
    if (it == null) return Future.value();
    return Fast.commit(_c('fees').doc(f.month).set({
      'items': {
        aptId: FeeItem(aptName: it.aptName, amount: it.amount, paid: paid ? it.amount : 0, paidAt: paid ? DateTime.now() : null).toMap(),
      },
    }, SetOptions(merge: true)));
  }

  // ---------- upkeep ----------
  Stream<List<MaintTask>> watchMaint() => _watch('maint', MaintTask.fromMap).map((l) => l..sort((a, b) => a.nextDue.compareTo(b.nextDue)));
  Future<void> saveMaint(MaintTask t) =>
      Fast.commit((t.id.isEmpty ? _c('maint').doc() : _c('maint').doc(t.id)).set(t.toMap(), SetOptions(merge: true)));
  Future<void> deleteMaint(String id) => Fast.commit(_c('maint').doc(id).delete());

  /// Marks the task done: next date moves on; a cost is added to the shared costs.
  Future<void> maintDone(MaintTask t, DateTime at, double cost, String note) async {
    final b = Refs.db.batch()
      ..set(_c('maint').doc(t.id), {
        'lastDone': Timestamp.fromDate(at),
        'nextDue': Timestamp.fromDate(BMath.addDays(at, t.everyDays)),
        'lastCost': cost,
        'history': FieldValue.arrayUnion([
          {'date': Timestamp.fromDate(at), 'cost': cost, 'note': note.trim()},
        ]),
      }, SetOptions(merge: true));
    if (cost > 0) {
      b.set(_c('expenses').doc(), CommonExpense(id: '', title: t.title, category: 'maintenance', amount: cost, date: at, note: note).toMap());
    }
    await Fast.commit(b.commit());
  }

  // ---------- staff ----------
  Stream<List<StaffMember>> watchStaff() => _watch('staff', StaffMember.fromMap).map((l) => l..sort((a, b) => a.name.compareTo(b.name)));
  Future<void> saveStaff(StaffMember s) =>
      Fast.commit((s.id.isEmpty ? _c('staff').doc() : _c('staff').doc(s.id)).set(s.toMap(), SetOptions(merge: true)));
  Future<void> deleteStaff(String id) => Fast.commit(_c('staff').doc(id).delete());

  /// Salary / advance / bonus: recorded on the person and as a shared cost.
  Future<void> payStaff(StaffMember s, double amount, String kind, DateTime at, String note, {required String costTitle}) async {
    final b = Refs.db.batch()
      ..set(_c('staff').doc(s.id), {
        'payments': FieldValue.arrayUnion([
          {'date': Timestamp.fromDate(at), 'amount': amount, 'kind': kind, 'note': note.trim()},
        ]),
      }, SetOptions(merge: true))
      ..set(_c('expenses').doc(), CommonExpense(id: '', title: costTitle, category: 'staff', amount: amount, date: at, note: note).toMap());
    await Fast.commit(b.commit());
  }

  Future<void> addLeave(StaffMember s, DateTime from, DateTime to, String note) => Fast.commit(_c('staff').doc(s.id).set({
    'leaves': FieldValue.arrayUnion([
      {'from': Timestamp.fromDate(from), 'to': Timestamp.fromDate(to), 'note': note.trim()},
    ]),
  }, SetOptions(merge: true)));
}
