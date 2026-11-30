/// Tiny calculator: + - × ÷ %, brackets, decimals, Arabic digits.
class Calc {
  Calc._();

  static const _ar = '٠١٢٣٤٥٦٧٨٩';

  static String _clean(String s) {
    final b = StringBuffer();
    for (final ch in s.split('')) {
      final i = _ar.indexOf(ch);
      if (i >= 0) {
        b.write(i);
      } else {
        b.write(switch (ch) {
          '×' || 'x' || 'X' => '*',
          '÷' => '/',
          '٫' || ',' => '.',
          '−' => '-',
          _ => ch,
        });
      }
    }
    return b.toString().replaceAll(' ', '');
  }

  /// Returns null when the expression is incomplete or invalid.
  static double? eval(String input) {
    final s = _clean(input);
    if (s.isEmpty) return null;
    try {
      final p = _Parser(s);
      final v = p.expr();
      if (p.i != s.length || v.isNaN || v.isInfinite) return null;
      return v;
    } catch (_) {
      return null;
    }
  }

  static String show(double v) {
    if (v == v.roundToDouble()) return v.toStringAsFixed(0);
    var t = v.toStringAsFixed(6);
    t = t.replaceFirst(RegExp(r'0+$'), '');
    return t.endsWith('.') ? t.substring(0, t.length - 1) : t;
  }
}

class _Parser {
  final String s;
  int i = 0;
  _Parser(this.s);

  String? get _c => i < s.length ? s[i] : null;

  double expr() {
    var v = term();
    while (_c == '+' || _c == '-') {
      final op = s[i++];
      final r = term();
      v = op == '+' ? v + r : v - r;
    }
    return v;
  }

  double term() {
    var v = factor();
    while (_c == '*' || _c == '/' || _c == '%') {
      final op = s[i++];
      if (op == '%' && (_c == null || '+-*/)'.contains(_c!))) {
        v = v / 100; // "50%" = 0.5
        continue;
      }
      final r = factor();
      v = switch (op) { '*' => v * r, '/' => v / r, _ => v % r };
    }
    return v;
  }

  double factor() {
    if (_c == '-') {
      i++;
      return -factor();
    }
    if (_c == '+') {
      i++;
      return factor();
    }
    if (_c == '(') {
      i++;
      final v = expr();
      if (_c == ')') i++;
      return v;
    }
    final start = i;
    while (_c != null && RegExp(r'[0-9.]').hasMatch(_c!)) {
      i++;
    }
    if (start == i) throw const FormatException();
    return double.parse(s.substring(start, i));
  }
}
