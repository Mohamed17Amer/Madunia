import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/fast.dart';
import '../firebase/refs.dart';
import '../models/app_user.dart';
import '../utils/usernames.dart';
import 'activity_repo.dart';
import 'places_repo.dart';
import 'users_repo.dart';

/// Role of a person typed in the quick setup.
enum SetupRole {
  resident,
  /// manager who also lives in the apartment
  manager,
  /// manager who does not live there (only manages)
  managerAway;

  bool get isManager => this != SetupRole.resident;
}

class SetupPerson {
  final String name;
  final String phone;
  final SetupRole role;
  /// Someone who already has an account (moved into the apartment).
  final AppUser? existing;
  const SetupPerson({this.name = '', this.phone = '', this.role = SetupRole.resident, this.existing});
}

class SetupApartment {
  final String name;
  final String floor;
  final List<SetupPerson> people;
  const SetupApartment({required this.name, this.floor = '', this.people = const []});
}

class SetupBuilding {
  /// Existing building id, or null to create one from [name].
  final String? id;
  final String name;
  final String kind;
  final String address;
  const SetupBuilding({this.id, this.name = '', this.kind = 'building', this.address = ''});
}

/// One line of the result: who was created and their login name.
class CreatedPerson {
  final String id;
  final String name;
  final String username;
  final String phone;
  final String apartment;
  final SetupRole role;
  final bool isNew;
  const CreatedPerson({
    required this.id,
    required this.name,
    required this.username,
    required this.phone,
    required this.apartment,
    required this.role,
    required this.isNew,
  });
}

class SetupResult {
  final String buildingId;
  final List<String> apartmentIds;
  final List<CreatedPerson> people;
  /// false = saved on the phone, will upload when the network is back.
  final bool synced;
  const SetupResult({required this.buildingId, required this.apartmentIds, required this.people, required this.synced});
}

/// Building + apartments + people + managers in ONE write batch: nothing
/// waits for the network in between, so the screen never freezes, and
/// either everything is saved or nothing is.
class SetupService {
  const SetupService();

  Future<SetupResult> apply({
    required AppUser actor,
    required SetupBuilding building,
    required List<SetupApartment> apartments,
  }) async {
    final writes = <void Function(WriteBatch)>[];
    final bRef = building.id == null ? Refs.buildingsCol().doc() : Refs.buildingsCol().doc(building.id);
    if (building.id == null) {
      writes.add((b) => b
        ..set(bRef, {
          'name': building.name.trim(),
          'kind': building.kind,
          'address': building.address.trim(),
          'ownerId': actor.id,
          'notes': '',
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        })
        ..set(Refs.user(actor.id), {'buildingIds': FieldValue.arrayUnion([bRef.id])}, SetOptions(merge: true)));
    }

    final taken = <String>{};
    String username(String name) {
      var u = '';
      do {
        u = Usernames.make(name, Usernames.suffix(4));
      } while (!taken.add(u));
      return u;
    }

    final created = <CreatedPerson>[];
    final aptIds = <String>[];
    for (final a in apartments) {
      if (a.name.trim().isEmpty) continue;
      final aRef = Refs.apartmentsCol().doc();
      aptIds.add(aRef.id);
      String? managerId;
      for (final p in a.people) {
        final ex = p.existing;
        if (ex == null && p.name.trim().isEmpty) continue;
        final id = ex?.id ?? Refs.usersCol().doc().id;
        if (p.role.isManager && managerId == null) managerId = id;
        final role = p.role.isManager && managerId == id ? UserRole.manager : UserRole.resident;
        if (ex == null) {
          final u = username(p.name);
          writes.add((b) => b.set(Refs.user(id), UsersRepo.newUserFields(
            username: u,
            fullName: p.name,
            phoneNumber: p.phone,
            role: role,
            apartmentId: aRef.id,
            livesHere: p.role != SetupRole.managerAway,
          )));
          created.add(CreatedPerson(id: id, name: p.name.trim(), username: u, phone: p.phone.trim(), apartment: a.name.trim(), role: p.role, isNew: true));
        } else {
          final keep = ex.role.rank >= role.rank;
          writes.add((b) => b.set(Refs.user(id), {
            'apartmentId': aRef.id,
            if (!keep) 'role': role.key,
            'livesHere': p.role != SetupRole.managerAway,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true)));
          created.add(CreatedPerson(id: id, name: ex.displayName, username: ex.uniqueName, phone: ex.phoneNumber, apartment: a.name.trim(), role: p.role, isNew: false));
        }
      }
      final mgr = managerId;
      writes.add((b) => b
        ..set(aRef, PlacesRepo.newApartmentFields(
          actor: actor,
          name: a.name,
          buildingId: bRef.id,
          floor: a.floor,
          address: building.address,
          managerId: mgr,
        ))
        ..set(Refs.activityCol(aRef.id).doc(), ActivityRepo.entry(actor, 'apartment_created', a.name.trim())));
    }

    // Firestore batches hold up to 500 writes; a few ops per item, so 150 a batch.
    var synced = true;
    for (var i = 0; i < writes.length; i += 150) {
      final batch = Refs.db.batch();
      for (final w in writes.skip(i).take(150)) {
        w(batch);
      }
      synced = await Fast.commit(batch.commit()) && synced;
    }
    return SetupResult(buildingId: bRef.id, apartmentIds: aptIds, people: created, synced: synced);
  }
}
