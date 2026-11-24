import 'package:flutter/widgets.dart';

import 'strings_ar.dart';
import 'strings_en.dart';

/// Tiny translation layer: every UI text lives in strings_ar.dart and
/// strings_en.dart with the same keys (checked by tool/check_strings.py).
extension L10nX on BuildContext {
  bool get isAr => Localizations.localeOf(this).languageCode == 'ar';

  String t(String key) {
    final map = isAr ? stringsAr : stringsEn;
    return map[key] ?? stringsAr[key] ?? key;
  }

  /// `tf('x_items', {'n': 3})` replaces `{n}` in the text.
  String tf(String key, Map<String, Object> args) {
    var s = t(key);
    args.forEach((k, v) => s = s.replaceAll('{$k}', v.toString()));
    return s;
  }
}
