import 'package:intl/intl.dart';

class Money {
  Money._();

  static final _fmt = NumberFormat('#,##0.##', 'en');

  /// Latin digits on purpose (easier to read amounts); currency in Arabic.
  static String format(num v, {bool withCurrency = true}) {
    final s = _fmt.format(v);
    return withCurrency ? '$s ج.م' : s;
  }

  /// Accepts Arabic-Indic digits and commas: "١٬٢٥٠" → 1250.
  static double? parse(String? input) {
    if (input == null) return null;
    var s = input.trim();
    const ar = '٠١٢٣٤٥٦٧٨٩';
    const fa = '۰۱۲۳۴۵۶۷۸۹';
    for (var i = 0; i < 10; i++) {
      s = s.replaceAll(ar[i], '$i').replaceAll(fa[i], '$i');
    }
    s = s.replaceAll('٬', '').replaceAll(',', '').replaceAll('٫', '.');
    s = s.replaceAll(RegExp(r'[^0-9.\-]'), '');
    if (s.isEmpty) return null;
    return double.tryParse(s);
  }

  /// Splits [total] on [n] people so the parts add up exactly.
  static List<double> split(double total, int n) {
    if (n <= 0) return const [];
    final cents = (total * 100).round();
    final base = cents ~/ n;
    final extra = cents % n;
    return List.generate(n, (i) => (base + (i < extra ? 1 : 0)) / 100);
  }
}
