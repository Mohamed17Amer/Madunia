/// Arabic search without diacritics: أ/إ/آ → ا, ة → ه, ى → ي, no tashkeel.
class Arabic {
  Arabic._();

  static final _diacritics = RegExp('[ً-ْـ]');

  static String normalize(String s) => s
      .toLowerCase()
      .replaceAll(_diacritics, '')
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      .trim();
}
