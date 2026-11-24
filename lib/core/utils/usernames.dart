import 'dart:math';

/// Usernames made from the person's name + 3 random characters: "ahmed" → "ahmedk7m".
/// Arabic names are written in Latin letters so the username is easy to type.
class Usernames {
  Usernames._();

  // No 0/o, 1/l/i: easy to read out loud and type.
  static const _alphabet = 'abcdefghjkmnpqrstuvwxyz23456789';
  static final _rand = Random.secure();

  static const _ar = <String, String>{
    'ا': 'a', 'أ': 'a', 'إ': 'e', 'آ': 'a', 'ب': 'b', 'ت': 't', 'ث': 's',
    'ج': 'g', 'ح': 'h', 'خ': 'kh', 'د': 'd', 'ذ': 'z', 'ر': 'r', 'ز': 'z',
    'س': 's', 'ش': 'sh', 'ص': 's', 'ض': 'd', 'ط': 't', 'ظ': 'z', 'ع': 'a',
    'غ': 'gh', 'ف': 'f', 'ق': 'k', 'ك': 'k', 'ل': 'l', 'م': 'm', 'ن': 'n',
    'ه': 'h', 'ة': 'a', 'و': 'o', 'ي': 'y', 'ى': 'a', 'ئ': 'e', 'ؤ': 'o',
    'ء': '', 'ـ': '',
  };

  static String suffix([int n = 3]) =>
      List.generate(n, (_) => _alphabet[_rand.nextInt(_alphabet.length)]).join();

  /// First word of [name] in lowercase Latin letters/digits (max 12), or 'user'.
  static String base(String name) {
    final first = name.trim().split(RegExp(r'\s+')).first;
    final b = StringBuffer();
    for (final ch in first.toLowerCase().split('')) {
      if (_ar.containsKey(ch)) {
        b.write(_ar[ch]);
      } else if (RegExp('[a-z0-9]').hasMatch(ch)) {
        b.write(ch);
      }
      // anything else (diacritics, symbols) is dropped
    }
    var s = b.toString();
    if (s.length > 12) s = s.substring(0, 12);
    return s.isEmpty ? 'user' : s;
  }

  static String make(String name, String suffix) => '${base(name)}$suffix';
}
