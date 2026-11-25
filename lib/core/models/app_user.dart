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
    this.active = true,
    this.createdAt,
    this.hasPin = false,
    this.pinVersion = 0,
    this.isDemo = false,
    this.livesHere = true,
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
    active: F.boolean(m['active'], true),
    createdAt: F.date(m['createdAt']),
    hasPin: F.boolean(m['hasPin']),
    pinVersion: F.integer(m['pinVersion']),
    isDemo: F.boolean(m['isDemo']),
    livesHere: F.boolean(m['livesHere'], true),
  );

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
