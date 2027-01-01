import '../firebase/refs.dart';

/// Hierarchy: platformOwner > buildingOwner > manager > resident.
enum UserRole { resident, manager, buildingOwner, platformOwner }

extension UserRoleX on UserRole {
  String get key => switch (this) {
    UserRole.resident => 'resident',
    UserRole.manager => 'manager',
    UserRole.buildingOwner => 'buildingOwner',
    UserRole.platformOwner => 'platformOwner',
  };

  int get rank => index;

  static UserRole parse(Object? v) => switch (v?.toString()) {
    'manager' => UserRole.manager,
    'buildingOwner' => UserRole.buildingOwner,
    'platformOwner' => UserRole.platformOwner,
    _ => UserRole.resident,
  };
}

/// Extra powers that can be given to anyone on top of their role.
class AppPerm {
  AppPerm._();
  static const bills = 'bills'; // add / edit bill lines and fixed monthly lines
  static const receipts = 'receipts'; // collect money, confirm payments
  static const ledger = 'ledger'; // apartment income / expenses
  static const maintenance = 'maintenance'; // handle maintenance requests
  static const announce = 'announce'; // announcements to residents
  static const residents = 'residents'; // add / edit residents
  static const ids = 'ids'; // review ID cards
  static const stories = 'stories'; // approve stories
  static const all = [bills, receipts, ledger, maintenance, announce, residents, ids, stories];
}

/// A document in `users`. v1 fields (uniqueName, phoneNumber, totals) are kept
/// exactly; every v2 field is optional so old documents still parse.
class AppUser {
  final String id;
  final String uniqueName;
  final String phoneNumber;
  final double totalDebitMoney;
  final double totalMoneyOwed;
  final double totalOwnedMoney;

  // v2
  final UserRole role;
  final String? apartmentId;
  final List<String> buildingIds; // for building owners
  final String fullName;
  final String whatsapp;
  final String email;
  final String job;
  final String roomLabel;
  final String emergencyName;
  final String emergencyPhone;
  final String bio;
  final DateTime? moveInDate;
  final int? avatarColor;
  /// Set when the person has a profile photo (userPhotos/{id}); changes with each new photo.
  final int? photoRev;
  final bool active;
  final DateTime? createdAt;

  /// PIN lock (Firebase Auth email/password behind the scenes).
  final bool hasPin;
  /// Bumped when a manager resets a forgotten PIN (gives a new auth account).
  final int pinVersion;

  /// Guest trial account (sandbox apartment, removed after 24 hours).
  final bool isDemo;

  /// False = "manager only": runs the apartment but doesn't live there, so
  /// shared bills / fixed lines / the apartment chat don't include them.
  final bool livesHere;
  /// v6: a tenant's lease — "buildingId/leaseId" (shows "My rent").
  final String rentRef;

  /// Flexible roles: a custom title ("أمين الصندوق") and extra powers given
  /// on top of the role, see [AppPerm].
  final String roleTitle;
  final List<String> extraPerms;

  /// National ID (v3). Required for people added from v3 on, within
  /// [idGraceDays] days of joining; the manager confirms it.
  final bool idRequired;
  final String nationalId;
  final String? idFrontId; // attachment id
  final String? idBackId;
  final String idStatus; // none | pending | verified | rejected
  final String idNote;

  static const idGraceDays = 10;

  /// Location sharing (v4): only when the person turned it on themselves.
  final bool locShare;
  final double? lastLat;
  final double? lastLng;
  final DateTime? lastLocAt;

  const AppUser({
    required this.id,
    required this.uniqueName,
    this.phoneNumber = '',
    this.totalDebitMoney = 0,
    this.totalMoneyOwed = 0,
    this.totalOwnedMoney = 0,
    this.role = UserRole.resident,
    this.apartmentId,
    this.buildingIds = const [],
    this.fullName = '',
    this.whatsapp = '',
    this.email = '',
    this.job = '',
    this.roomLabel = '',
    this.emergencyName = '',
    this.emergencyPhone = '',
    this.bio = '',
    this.moveInDate,
    this.avatarColor,
    this.photoRev,
    this.active = true,
    this.createdAt,
    this.hasPin = false,
    this.pinVersion = 0,
    this.isDemo = false,
    this.livesHere = true,
    this.rentRef = '',
    this.roleTitle = '',
    this.extraPerms = const [],
    this.idRequired = false,
    this.nationalId = '',
    this.idFrontId,
    this.idBackId,
    this.idStatus = 'none',
    this.idNote = '',
    this.locShare = false,
    this.lastLat,
    this.lastLng,
    this.lastLocAt,
  });

  factory AppUser.fromMap(Map<String, dynamic> m, String id) => AppUser(
    id: id,
    uniqueName: F.str(m['uniqueName']),
    phoneNumber: F.str(m['phoneNumber']),
    totalDebitMoney: F.dbl(m['totalDebitMoney']),
    totalMoneyOwed: F.dbl(m['totalMoneyOwed']),
    totalOwnedMoney: F.dbl(m['totalOwnedMoney']),
    role: UserRoleX.parse(m['role']),
    apartmentId: F.strOrNull(m['apartmentId']),
    buildingIds: F.strList(m['buildingIds']),
    fullName: F.str(m['fullName']),
    whatsapp: F.str(m['whatsapp']),
    email: F.str(m['email']),
    job: F.str(m['job']),
    roomLabel: F.str(m['roomLabel']),
    emergencyName: F.str(m['emergencyName']),
    emergencyPhone: F.str(m['emergencyPhone']),
    bio: F.str(m['bio']),
    moveInDate: F.date(m['moveInDate']),
    avatarColor: m['avatarColor'] is int ? m['avatarColor'] as int : null,
    photoRev: m['photoRev'] is int ? m['photoRev'] as int : null,
    active: F.boolean(m['active'], true),
    createdAt: F.date(m['createdAt']),
    hasPin: F.boolean(m['hasPin']),
    pinVersion: F.integer(m['pinVersion']),
    isDemo: F.boolean(m['isDemo']),
    livesHere: F.boolean(m['livesHere'], true),
    rentRef: F.str(m['rentRef']),
    roleTitle: F.str(m['roleTitle']),
    extraPerms: F.strList(m['extraPerms']),
    idRequired: F.boolean(m['idRequired']),
    nationalId: F.str(m['nationalId']),
    idFrontId: F.strOrNull(m['idFrontId']),
    idBackId: F.strOrNull(m['idBackId']),
    idStatus: F.str(m['idStatus'], 'none'),
    idNote: F.str(m['idNote']),
    locShare: F.boolean(m['locShare']),
    lastLat: (F.map(m['lastLoc'])['lat'] as num?)?.toDouble(),
    lastLng: (F.map(m['lastLoc'])['lng'] as num?)?.toDouble(),
    lastLocAt: F.date(F.map(m['lastLoc'])['at']),
  );

  bool get hasLocation => lastLat != null && lastLng != null;

  bool has(String perm) => extraPerms.contains(perm);

  /// ID still missing (or rejected) for someone who must upload it.
  bool get idMissing => idRequired && !isDemo && (idStatus == 'none' || idStatus == 'rejected');

  /// Days left to upload the ID (negative = late).
  int get idDaysLeft {
    final start = createdAt ?? DateTime.now();
    return start.add(const Duration(days: idGraceDays)).difference(DateTime.now()).inDays;
  }

  bool get idOverdue => idMissing && idDaysLeft < 0;

  /// Name to show in the UI.
  String get displayName => fullName.trim().isNotEmpty ? fullName : uniqueName;

  String get initials {
    final parts = displayName.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    String first(String w) => String.fromCharCode(w.runes.first);
    if (parts.length == 1) return first(parts.first);
    return '${first(parts.first)}${first(parts[1])}';
  }

  /// What the resident still has to pay after credits.
  double get netDue => totalMoneyOwed - totalOwnedMoney;

  bool get isManager => role.rank >= UserRole.manager.rank;
  bool get isBuildingOwner => role.rank >= UserRole.buildingOwner.rank;
  bool get isPlatformOwner => role == UserRole.platformOwner;

  /// 0..1 — how much of the profile is filled.
  double get profileCompletion {
    final fields = [
      fullName,
      phoneNumber,
      whatsapp,
      email,
      job,
      roomLabel,
      emergencyName,
      emergencyPhone,
    ];
    final filled = fields.where((f) => f.trim().isNotEmpty).length +
        (moveInDate != null ? 1 : 0);
    return filled / (fields.length + 1);
  }
}
