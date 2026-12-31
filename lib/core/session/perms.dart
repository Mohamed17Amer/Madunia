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
      can(u, apt, AppPerm.ledger) ||
      (u.apartmentId == apt.id &&
          (apt.shareLedgerWithResidents || apt.ledgerYears.values.any((y) => y.residentSees)));

  /// Manager powers, or one power given to this person in this apartment.
  static bool can(AppUser u, Apartment apt, String perm) =>
      canManageApartment(u, apt) || (u.apartmentId == apt.id && u.has(perm));

  /// Deposits ("فلوس التأمين") are for the apartment's manager / owners only.
  static bool canSeeDeposits(AppUser u, Apartment apt) => canManageApartment(u, apt);

  /// Roles [u] is allowed to give to other people.
  /// Extra powers [u] may hand out (only what they have themselves).
  static List<String> grantablePerms(AppUser u) =>
      u.isManager ? AppPerm.all : const [];

  static List<UserRole> assignableRoles(AppUser u) => switch (u.role) {
    UserRole.platformOwner => UserRole.values,
    UserRole.buildingOwner => [UserRole.resident, UserRole.manager, UserRole.buildingOwner],
    UserRole.manager => [UserRole.resident, UserRole.manager],
    UserRole.resident => const [],
  };
}
