import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../prayer/prayer_times.dart';

/// A notification sound: the phone's default, one shipped with the app
/// (Android res/raw) or a clip the person made (content:// URI).
class Tone {
  final String id;
  /// Translation key for built-ins; the person's own name for custom tones.
  final String label;
  /// default | raw | uri
  final String kind;
  final String value;
  const Tone({required this.id, required this.label, this.kind = 'raw', this.value = ''});

  bool get custom => kind == 'uri';

  /// A notification channel can't change its sound later, so the channel id
  /// carries the tone (a changed clip = a new id).
  String get channelKey => kind == 'uri' ? '${id}_${value.hashCode.toUnsigned(20)}' : id;

  Map<String, dynamic> toJson() => {'id': id, 'label': label, 'kind': kind, 'value': value};
  factory Tone.fromJson(Map<String, dynamic> j) =>
      Tone(id: j['id'] as String, label: j['label'] as String? ?? '', kind: j['kind'] as String? ?? 'uri', value: j['value'] as String? ?? '');
}

/// What a tone is used for (each one can have its own tone).
class TonePurpose {
  TonePurpose._();
  static String prayer(Prayer p) => 'prayer_${p.name}';
  static const salawat = 'salawat';
  static const daily = 'daily';
}

class Tones {
  Tones._();
  static final _p = SharedPreferencesAsync();
  static const _libKey = 'tones_lib_v1';
  static const _channel = MethodChannel('madunia/sounds');

  static const phoneDefault = Tone(id: 'default', label: 'tone_default', kind: 'default');
  static const chime = Tone(id: 'chime', label: 'tone_chime', value: 'prayer_chime');
  static const elaSalati = Tone(id: 'ela_salati', label: 'tone_ela_salati', value: 'ela_salati');
  static const salawat = Tone(id: 'salawat', label: 'tone_salawat', value: 'salawat');
  static const alarm = Tone(id: 'alarm', label: 'tone_alarm', value: 'alarm_tone');
  static const builtIns = [elaSalati, salawat, chime, alarm, phoneDefault];

  /// Full-length sounds shipped as Flutter assets, to cut new clips from.
  static const sources = {'assets/sounds/ela_salati_full.mp3': 'tone_ela_salati_full'};

  /// Defaults when the person hasn't picked anything.
  static Tone defaultFor(String purpose) => switch (purpose) {
    TonePurpose.salawat => salawat,
    TonePurpose.daily => phoneDefault,
    _ => elaSalati,
  };

  static bool get canMakeCustom => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  // ---------------- library (device) ----------------

  static Future<List<Tone>> custom() async {
    try {
      final raw = await _p.getString(_libKey);
      if (raw == null) return [];
      return (jsonDecode(raw) as List).map((e) => Tone.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<List<Tone>> all() async => [...builtIns, ...await custom()];

  static Future<Tone> byId(String? id, String purpose) async {
    if (id == null) return defaultFor(purpose);
    for (final t in await all()) {
      if (t.id == id) return t;
    }
    return defaultFor(purpose);
  }

  /// Registers [bytes] (an MP3 / WAV clip) as a notification sound.
  static Future<Tone> addCustom(String label, Uint8List bytes, {bool wav = false}) async {
    final id = 'c${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
    final file = '$id.${wav ? 'wav' : 'mp3'}';
    final uri = await _channel.invokeMethod<String>('save', {
      'name': file,
      'bytes': bytes,
      'mime': wav ? 'audio/wav' : 'audio/mpeg',
    });
    if (uri == null) throw StateError('save');
    final t = Tone(id: id, label: label.trim().isEmpty ? file : label.trim(), kind: 'uri', value: uri);
    final list = [...await custom(), t];
    await _p.setString(_libKey, jsonEncode(list.map((e) => e.toJson()).toList()));
    return t;
  }

  static Future<void> remove(Tone t) async {
    if (!t.custom) return;
    try {
      await _channel.invokeMethod('delete', {'uri': t.value});
    } catch (_) {}
    final list = (await custom()).where((e) => e.id != t.id).toList();
    await _p.setString(_libKey, jsonEncode(list.map((e) => e.toJson()).toList()));
  }

  // ---------------- choices (per profile) ----------------

  /// The signed-in person on this phone: each profile keeps its own tones.
  static String uid = 'device';

  static String _choiceKey(String u) => 'tones_choice_$u';

  static Future<Map<String, String>> choices([String? forUid]) async {
    try {
      final raw = await _p.getString(_choiceKey(forUid ?? uid));
      if (raw == null) return {};
      return Map<String, String>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return {};
    }
  }

  static Future<void> choose(String purpose, String toneId, [String? forUid]) async {
    final m = {...await choices(forUid), purpose: toneId};
    await _p.setString(_choiceKey(forUid ?? uid), jsonEncode(m));
  }

  /// Tone for [purpose] for the current profile.
  static Future<Tone> forPurpose(String purpose) async => byId((await choices())[purpose], purpose);
}
