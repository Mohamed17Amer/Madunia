import '../models/apartment.dart';
import '../models/app_user.dart';

/// Who may do what. There is no server-side auth (login is username only),
/// so these checks shape the UI; see docs/SECURITY.md for the limits.
class Perms {
  Perms._();

  static bool canManageApartment(AppUser u, Apartment apt) {
    if (u.isPlatformOwner) return true;
    if (u.role == UserRole.buildingOwner) {
      return apt.buildingId != null && u.buildingIds.contains(apt.buildingId);
    }
    if (u.role == UserRole.manager) {
      return u.apartmentId == apt.id &&
          (apt.managerId == null || apt.managerId == u.id);
    }
    return false;
  }

  static bool canSeeApartment(AppUser u, Apartment apt) =>
      canManageApartment(u, apt) || u.apartmentId == apt.id;

  static bool canSeeLedger(AppUser u, Apartment apt) =>
      canManageApartment(u, apt) ||
      (u.apartmentId == apt.id && apt.shareLedgerWithResidents);

  /// Roles [u] is allowed to give to other people.
  static List<UserRole> assignableRoles(AppUser u) => switch (u.role) {
    UserRole.platformOwner => UserRole.values,
    UserRole.buildingOwner => [UserRole.resident, UserRole.manager],
    UserRole.manager => [UserRole.resident],
    UserRole.resident => const [],
  };
}
