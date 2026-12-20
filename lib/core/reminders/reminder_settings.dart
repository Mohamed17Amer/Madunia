import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../prayer/prayer_times.dart';

/// One alarm set by the person.
class Alarm {
  final int hour;
  final int minute;
  final String label;
  /// 1 = Monday ... 7 = Sunday; empty = once.
  final List<int> days;
  final bool enabled;
  const Alarm({required this.hour, required this.minute, this.label = '', this.days = const [], this.enabled = true});

  Alarm copyWith({int? hour, int? minute, String? label, List<int>? days, bool? enabled}) => Alarm(
    hour: hour ?? this.hour,
    minute: minute ?? this.minute,
    label: label ?? this.label,
    days: days ?? this.days,
    enabled: enabled ?? this.enabled,
  );

  Map<String, dynamic> toJson() => {'h': hour, 'm': minute, 'l': label, 'd': days, 'e': enabled};
  factory Alarm.fromJson(Map<String, dynamic> j) => Alarm(
    hour: (j['h'] as num?)?.toInt() ?? 7,
    minute: (j['m'] as num?)?.toInt() ?? 0,
    label: j['l'] as String? ?? '',
    days: ((j['d'] as List?) ?? const []).map((e) => (e as num).toInt()).toList(),
    enabled: j['e'] as bool? ?? true,
  );
}

/// Phone-side reminder choices (stored on this device only).
class ReminderSettings {
  final bool dailyOn;
  final int dailyHour;
  final int dailyMinute;
  final bool prayerOn;
  final Set<Prayer> prayers;
  /// Minutes added to each calculated time (to match the local mosque).
  final Map<Prayer, int> offsets;
  final double? lat;
  final double? lng;
  final String place;
  final List<Alarm> alarms;
  final bool phoneNotifications;
  /// "صلِّ على محمد ﷺ" every [salawatEvery] minutes between the two hours.
  final bool salawatOn;
  final int salawatEvery;
  final int salawatFrom;
  final int salawatTo;

  const ReminderSettings({
    this.dailyOn = true,
    this.dailyHour = 8,
    this.dailyMinute = 0,
    this.prayerOn = true,
    this.prayers = const {Prayer.fajr, Prayer.dhuhr, Prayer.asr, Prayer.maghrib, Prayer.isha},
    this.offsets = const {},
    this.lat,
    this.lng,
    this.place = '',
    this.alarms = const [],
    this.phoneNotifications = true,
    this.salawatOn = true,
    this.salawatEvery = 30,
    this.salawatFrom = 8,
    this.salawatTo = 23,
  });

  PrayerTimes get calculator => lat == null || lng == null ? PrayerTimes.cairo : PrayerTimes(lat: lat!, lng: lng!);

  ReminderSettings copyWith({
    bool? dailyOn,
    int? dailyHour,
    int? dailyMinute,
    bool? prayerOn,
    Set<Prayer>? prayers,
    Map<Prayer, int>? offsets,
    double? lat,
    double? lng,
    String? place,
    List<Alarm>? alarms,
    bool? phoneNotifications,
    bool? salawatOn,
    int? salawatEvery,
    int? salawatFrom,
    int? salawatTo,
  }) => ReminderSettings(
    dailyOn: dailyOn ?? this.dailyOn,
    dailyHour: dailyHour ?? this.dailyHour,
    dailyMinute: dailyMinute ?? this.dailyMinute,
    prayerOn: prayerOn ?? this.prayerOn,
    prayers: prayers ?? this.prayers,
    offsets: offsets ?? this.offsets,
    lat: lat ?? this.lat,
    lng: lng ?? this.lng,
    place: place ?? this.place,
    alarms: alarms ?? this.alarms,
    phoneNotifications: phoneNotifications ?? this.phoneNotifications,
    salawatOn: salawatOn ?? this.salawatOn,
    salawatEvery: salawatEvery ?? this.salawatEvery,
    salawatFrom: salawatFrom ?? this.salawatFrom,
    salawatTo: salawatTo ?? this.salawatTo,
  );

  Map<String, dynamic> toJson() => {
    'dailyOn': dailyOn,
    'dailyHour': dailyHour,
    'dailyMinute': dailyMinute,
    'prayerOn': prayerOn,
    'prayers': prayers.map((p) => p.name).toList(),
    'offsets': {for (final e in offsets.entries) e.key.name: e.value},
    'lat': lat,
    'lng': lng,
    'place': place,
    'alarms': alarms.map((a) => a.toJson()).toList(),
    'phone': phoneNotifications,
    'salawatV': 2,
    'salawatOn': salawatOn,
    'salawatEvery': salawatEvery,
    'salawatFrom': salawatFrom,
    'salawatTo': salawatTo,
  };

  factory ReminderSettings.fromJson(Map<String, dynamic> j) {
    Prayer? p(String n) => Prayer.values.where((x) => x.name == n).firstOrNull;
    return ReminderSettings(
      dailyOn: j['dailyOn'] as bool? ?? true,
      dailyHour: (j['dailyHour'] as num?)?.toInt() ?? 8,
      dailyMinute: (j['dailyMinute'] as num?)?.toInt() ?? 0,
      prayerOn: j['prayerOn'] as bool? ?? true,
      prayers: {for (final n in (j['prayers'] as List? ?? Prayer.values.map((e) => e.name))) ?p(n.toString())},
      offsets: {
        for (final e in ((j['offsets'] as Map?) ?? const {}).entries)
          if (p(e.key.toString()) != null) p(e.key.toString())!: (e.value as num).toInt(),
      },
      lat: (j['lat'] as num?)?.toDouble(),
      lng: (j['lng'] as num?)?.toDouble(),
      place: j['place'] as String? ?? '',
      alarms: ((j['alarms'] as List?) ?? const []).map((e) => Alarm.fromJson(Map<String, dynamic>.from(e as Map))).toList(),
      phoneNotifications: j['phone'] as bool? ?? true,
      // settings saved before v5.1 get the new default (on, every 30 minutes)
      salawatOn: j['salawatV'] == null ? true : j['salawatOn'] as bool? ?? true,
      salawatEvery: j['salawatV'] == null ? 30 : (j['salawatEvery'] as num?)?.toInt() ?? 30,
      salawatFrom: (j['salawatFrom'] as num?)?.toInt() ?? 8,
      salawatTo: (j['salawatTo'] as num?)?.toInt() ?? 23,
    );
  }
}

class ReminderStore {
  ReminderStore._();
  static final _p = SharedPreferencesAsync();
  static const _key = 'reminders_v1';

  static Future<ReminderSettings> load() async {
    try {
      final raw = await _p.getString(_key);
      if (raw == null) return const ReminderSettings();
      return ReminderSettings.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    } catch (_) {
      return const ReminderSettings();
    }
  }

  static Future<void> save(ReminderSettings s) => _p.setString(_key, jsonEncode(s.toJson()));
}
