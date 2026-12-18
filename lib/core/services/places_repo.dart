import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/fast.dart';
import '../firebase/refs.dart';
import '../models/apartment.dart';
import '../models/app_user.dart';
import 'activity_repo.dart';
import 'users_repo.dart';

/// Buildings / compounds and their apartments.
class PlacesRepo {
  const PlacesRepo();
  static const _activity = ActivityRepo();
  static const _users = UsersRepo();

  // ---------------- buildings ----------------

  Stream<List<Building>> watchBuildings({String? ownerId}) {
    Query<Map<String, dynamic>> q = Refs.buildingsCol();
    if (ownerId != null) q = q.where('ownerId', isEqualTo: ownerId);
    return q.snapshots().map((s) {
      final list = s.docs.map((d) => Building.fromMap(d.data(), d.id)).toList();
      list.sort((a, b) => a.name.compareTo(b.name));
      return list;
    });
  }

  Stream<Building?> watchBuilding(String id) =>
      Refs.buildingsCol().doc(id).snapshots().map((d) {
        final data = d.data();
        return data == null ? null : Building.fromMap(data, d.id);
      });

  Future<String> saveBuilding({
    String? id,
    required String name,
    required String kind,
    required String address,
    required String ownerId,
    String notes = '',
  }) async {
    final data = {
      'name': name.trim(),
      'kind': kind,
      'address': address.trim(),
      'ownerId': ownerId,
      'notes': notes.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    final ref = id == null ? Refs.buildingsCol().doc() : Refs.buildingsCol().doc(id);
    final b = Refs.db.batch()
      ..set(ref, {...data, if (id == null) 'createdAt': FieldValue.serverTimestamp()}, SetOptions(merge: true))
      // keep owner's list in sync
      ..set(Refs.user(ownerId), {'buildingIds': FieldValue.arrayUnion([ref.id])}, SetOptions(merge: true));
    await Fast.commit(b.commit());
    return ref.id;
  }

  /// Only empty buildings can be deleted.
  Future<bool> deleteBuilding(Building b) async {
    final apts = await Refs.apartmentsCol()
        .where('buildingId', isEqualTo: b.id)
        .limit(1)
        .get();
    if (apts.docs.isNotEmpty) return false;
    await Refs.buildingsCol().doc(b.id).delete();
    if (b.ownerId.isNotEmpty) {
      await Refs.user(b.ownerId).set({
        'buildingIds': FieldValue.arrayRemove([b.id]),
      }, SetOptions(merge: true));
    }
    return true;
  }

  // ---------------- apartments ----------------

  Stream<Apartment?> watchApartment(String id) =>
      Refs.apartment(id).snapshots().map((d) {
        final data = d.data();
        if (data == null) {
          return id == Refs.legacyApartmentId
              ? Apartment.legacyPlaceholder()
              : null;
        }
        return Apartment.fromMap(data, d.id);
      });

  Future<Apartment?> getApartment(String id) async {
    final d = await Fast.doc(Refs.apartment(id));
    final data = d.data();
    if (data == null) {
      return id == Refs.legacyApartmentId ? Apartment.legacyPlaceholder() : null;
    }
    return Apartment.fromMap(data, d.id);
  }

  Stream<List<Apartment>> watchApartments({String? buildingId}) {
    Query<Map<String, dynamic>> q = Refs.apartmentsCol();
    if (buildingId != null) q = q.where('buildingId', isEqualTo: buildingId);
    return q.snapshots().map((s) {
      final list = s.docs.map((d) => Apartment.fromMap(d.data(), d.id)).toList();
      list.sort((a, b) => a.name.compareTo(b.name));
      return list;
    });
  }

  Future<String> createApartment({
    required AppUser actor,
    required String name,
    String? buildingId,
    String floor = '',
    String address = '',
    int dueDay = 5,
  }) async {
    final ref = Refs.apartmentsCol().doc();
    await Fast.commit(ref.set(newApartmentFields(actor: actor, name: name, buildingId: buildingId, floor: floor, address: address, dueDay: dueDay)));
    await _activity.log(ref.id, actor, 'apartment_created', name);
    return ref.id;
  }

  /// Fields of a new apartment (shared by [createApartment] and batch setup).
  static Map<String, dynamic> newApartmentFields({
    required AppUser actor,
    required String name,
    String? buildingId,
    String floor = '',
    String address = '',
    int dueDay = 5,
    String? managerId,
  }) => {
      'name': name.trim(),
      'buildingId': buildingId,
      'floor': floor.trim(),
      'address': address.trim(),
      'dueDay': dueDay,
      'rules': Apartment.defaultRules,
      'shareLedgerWithResidents': true,
      'residentsSeeEachOther': false,
      'autoIncomeOnConfirm': true,
      'payment': const PaymentInfo().toMap(),
      'createdById': actor.id,
      if (managerId != null) 'managerId': managerId,
      'createdAt': FieldValue.serverTimestamp(),
    };

  Future<void> updateApartment(
    String id,
    AppUser actor,
    Map<String, dynamic> fields,
  ) async {
    await Fast.commit(Refs.apartment(id).set({
      ...fields,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true)));
    await _activity.log(id, actor, 'apartment_settings', fields.keys.join(', '));
  }

  /// Make [userId] the manager. The previous manager becomes a resident.
  /// Pass [user] / [oldManager] when you already have them (no extra reads).
  Future<void> setManager({
    required AppUser actor,
    required Apartment apt,
    required String userId,
    AppUser? user,
    AppUser? oldManager,
  }) async {
    final old = apt.managerId;
    final b = Refs.db.batch();
    if (old != null && old.isNotEmpty && old != userId) {
      final oldUser = oldManager ?? await _users.byId(old);
      if (oldUser != null && oldUser.role == UserRole.manager) {
        b.set(Refs.user(old), {'role': UserRole.resident.key, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
      }
    }
    final u = user ?? await _users.byId(userId);
    final keepHigher = u != null && u.role.rank > UserRole.manager.rank;
    b
      ..set(Refs.user(userId), {
        'apartmentId': apt.id,
        if (!keepHigher) 'role': UserRole.manager.key,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true))
      ..set(Refs.apartment(apt.id), {'managerId': userId, 'name': apt.name}, SetOptions(merge: true));
    await Fast.commit(b.commit());
    await _activity.log(apt.id, actor, 'manager_changed', u?.displayName ?? userId);
  }

  /// Only an apartment with no residents can be deleted.
  Future<bool> deleteApartment(AppUser actor, Apartment apt) async {
    final users = await Refs.usersCol()
        .where('apartmentId', isEqualTo: apt.id)
        .limit(1)
        .get();
    if (users.docs.isNotEmpty) return false;
    await Refs.apartment(apt.id).delete();
    return true;
  }
}
