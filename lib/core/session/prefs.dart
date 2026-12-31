import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Saved account on this device (for "switch user").
class SavedAccount {
  final String userId;
  final String username;
  final String displayName;
  final String role;

  const SavedAccount({
    required this.userId,
    required this.username,
    required this.displayName,
    required this.role,
  });

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'username': username,
    'displayName': displayName,
    'role': role,
  };

  factory SavedAccount.fromJson(Map<String, dynamic> j) => SavedAccount(
    userId: j['userId']?.toString() ?? '',
    username: j['username']?.toString() ?? '',
    displayName: j['displayName']?.toString() ?? '',
    role: j['role']?.toString() ?? 'resident',
  );
}

/// Device storage. Works on Android, iOS, web and desktop.
class Prefs {
  Prefs._();

  static final SharedPreferencesAsync _p = SharedPreferencesAsync();

  static const _kAccounts = 'accounts_v2';
  static const _kCurrent = 'current_user_id';
  static const _kTheme = 'theme_mode';
  static const _kLocale = 'locale';
  static const _kSeed = 'seed_color';
  static const _kRotate = 'rotate_colors_seconds';
  static const _kTextScale = 'text_scale';
  static const _kSeenNotif = 'seen_notifications_at';
  static const _kOnboarded = 'onboarded';

  static Future<List<SavedAccount>> accounts() async {
    final raw = await _p.getString(_kAccounts);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list
          .whereType<Map>()
          .map((e) => SavedAccount.fromJson(Map<String, dynamic>.from(e)))
          .where((a) => a.userId.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveAccounts(List<SavedAccount> list) =>
      _p.setString(_kAccounts, jsonEncode(list.map((e) => e.toJson()).toList()));

  static Future<String?> currentUserId() => _p.getString(_kCurrent);
  static Future<void> setCurrentUserId(String? id) =>
      id == null ? _p.remove(_kCurrent) : _p.setString(_kCurrent, id);

  static Future<String?> themeMode() => _p.getString(_kTheme);
  static Future<void> setThemeMode(String v) => _p.setString(_kTheme, v);

  static Future<String?> locale() => _p.getString(_kLocale);
  static Future<void> setLocale(String v) => _p.setString(_kLocale, v);

  static Future<int?> seed() => _p.getInt(_kSeed);
  static Future<void> setSeed(int v) => _p.setInt(_kSeed, v);

  static Future<int?> rotateSeconds() => _p.getInt(_kRotate);
  static Future<void> setRotateSeconds(int v) => _p.setInt(_kRotate, v);

  static Future<double?> textScale() => _p.getDouble(_kTextScale);
  static Future<void> setTextScale(double v) => _p.setDouble(_kTextScale, v);

  static Future<int?> seenNotificationsAt(String uid) =>
      _p.getInt('$_kSeenNotif.$uid');
  static Future<void> setSeenNotificationsAt(String uid, int ms) =>
      _p.setInt('$_kSeenNotif.$uid', ms);

  /// Seasonal greetings already shown on this device (per user).
  static Future<bool> greetingSeen(String uid, String id) async =>
      (await _p.getBool('greet_${uid}_$id')) ?? false;
  static Future<void> setGreetingSeen(String uid, String id) => _p.setBool('greet_${uid}_$id', true);

  static Future<bool> onboarded() async => (await _p.getBool(_kOnboarded)) ?? false;
  static Future<void> setOnboarded() => _p.setBool(_kOnboarded, true);
}
