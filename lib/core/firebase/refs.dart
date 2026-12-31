import 'package:cloud_firestore/cloud_firestore.dart';

/// All Firestore paths in one place.
///
/// The first block is the LEGACY schema used by Madunia v1 and madunia_admin.
/// Those names and fields must never be renamed: old data lives there.
class Refs {
  Refs._();

  static FirebaseFirestore get db => FirebaseFirestore.instance;

  // ---------- legacy (v1) — do not rename ----------
  static const users = 'users';
  static const debitItems = 'debitItems'; // what the resident owes
  static const ownedItems = 'ownedItems'; // what the apartment owes the resident (credit)
  static const monthlyDebits = 'monthlyDebits'; // recurring templates
  static const system = 'system';

  // ---------- v2 ----------
  static const buildings = 'buildings';
  static const apartments = 'apartments';
  static const ledger = 'ledger';
  static const maintenance = 'maintenance';
  static const paymentClaims = 'paymentClaims';
  static const activity = 'activity';
  static const notifications = 'notifications';
  static const attachments = 'attachments';
  static const chunks = 'chunks';
  static const platform = 'platform';
  static const inquiries = 'inquiries';
  static const developers = 'developers';
  // v3
  static const deposits = 'deposits';
  static const chats = 'chats';
  static const messages = 'messages';
  static const stories = 'stories';

  /// Apartment id given to v1 users that had no apartment.
  static const legacyApartmentId = 'legacy';

  static CollectionReference<Map<String, dynamic>> usersCol() =>
      db.collection(users);
  static DocumentReference<Map<String, dynamic>> user(String id) =>
      usersCol().doc(id);
  static CollectionReference<Map<String, dynamic>> debitCol(String userId) =>
      user(userId).collection(debitItems);
  static CollectionReference<Map<String, dynamic>> ownedCol(String userId) =>
      user(userId).collection(ownedItems);
  static CollectionReference<Map<String, dynamic>> templatesCol() =>
      db.collection(monthlyDebits);

  static CollectionReference<Map<String, dynamic>> buildingsCol() =>
      db.collection(buildings);
  static CollectionReference<Map<String, dynamic>> apartmentsCol() =>
      db.collection(apartments);
  static DocumentReference<Map<String, dynamic>> apartment(String id) =>
      apartmentsCol().doc(id);
  static CollectionReference<Map<String, dynamic>> ledgerCol(String aptId) =>
      apartment(aptId).collection(ledger);
  static CollectionReference<Map<String, dynamic>> maintenanceCol(
    String aptId,
  ) => apartment(aptId).collection(maintenance);
  static CollectionReference<Map<String, dynamic>> claimsCol(String aptId) =>
      apartment(aptId).collection(paymentClaims);
  static CollectionReference<Map<String, dynamic>> activityCol(String aptId) =>
      apartment(aptId).collection(activity);
  static CollectionReference<Map<String, dynamic>> inquiriesCol(String aptId) =>
      apartment(aptId).collection(inquiries);
  static CollectionReference<Map<String, dynamic>> depositsCol(String aptId) =>
      apartment(aptId).collection(deposits);
  static CollectionReference<Map<String, dynamic>> chatsCol() => db.collection(chats);
  static DocumentReference<Map<String, dynamic>> chat(String id) => chatsCol().doc(id);
  static CollectionReference<Map<String, dynamic>> messagesCol(String chatId) =>
      chat(chatId).collection(messages);
  static CollectionReference<Map<String, dynamic>> storiesCol() => db.collection(stories);
  static CollectionReference<Map<String, dynamic>> developersCol() =>
      db.collection(developers);
  static CollectionReference<Map<String, dynamic>> notificationsCol() =>
      db.collection(notifications);
  static CollectionReference<Map<String, dynamic>> greetingsCol() =>
      db.collection('greetings');
  static CollectionReference<Map<String, dynamic>> attachmentsCol() =>
      db.collection(attachments);
  static DocumentReference<Map<String, dynamic>> platformConfig() =>
      db.collection(platform).doc('config');
}

/// Safe readers for loosely-typed Firestore maps.
class F {
  F._();

  static String str(Object? v, [String fallback = '']) =>
      v == null ? fallback : v.toString();

  static String? strOrNull(Object? v) {
    if (v == null) return null;
    final s = v.toString();
    return s.isEmpty ? null : s;
  }

  static double dbl(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? 0;
    return 0;
  }

  static int integer(Object? v, [int fallback = 0]) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v) ?? fallback;
    return fallback;
  }

  static bool boolean(Object? v, [bool fallback = false]) {
    if (v is bool) return v;
    return fallback;
  }

  static DateTime? date(Object? v) {
    if (v == null) return null;
    if (v is Timestamp) return v.toDate();
    if (v is DateTime) return v;
    if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
    if (v is String) return DateTime.tryParse(v);
    return null;
  }

  static List<String> strList(Object? v) {
    if (v is List) return v.map((e) => e.toString()).toList();
    return const [];
  }

  static Map<String, dynamic> map(Object? v) {
    if (v is Map) return Map<String, dynamic>.from(v);
    return <String, dynamic>{};
  }

  static Timestamp? ts(DateTime? d) => d == null ? null : Timestamp.fromDate(d);
}
