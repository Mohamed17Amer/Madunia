import 'package:intl/intl.dart';

class Dates {
  Dates._();

  static const _arMonths = [
    'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو',
    'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
  ];
  static const _enMonths = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// 'yyyy-MM'
  static String ym(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

  static DateTime? parseYm(String? s) {
    if (s == null) return null;
    final p = s.split('-');
    if (p.length < 2) return null;
    final y = int.tryParse(p[0]);
    final m = int.tryParse(p[1]);
    if (y == null || m == null) return null;
    return DateTime(y, m);
  }

  static String monthLabel(DateTime d, {bool ar = true}) =>
      '${(ar ? _arMonths : _enMonths)[d.month - 1]} ${d.year}';

  /// 1 = Monday ... 7 = Sunday.
  static String weekdayShort(int d, {bool ar = true}) => ar
      ? const ['الاتنين', 'التلات', 'الأربع', 'الخميس', 'الجمعة', 'السبت', 'الحد'][(d - 1) % 7]
      : const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][(d - 1) % 7];

  static String day(DateTime? d) =>
      d == null ? '-' : DateFormat('d/M/yyyy', 'en').format(d);

  static String dayTime(DateTime? d) =>
      d == null ? '-' : DateFormat('d/M/yyyy  h:mm a', 'en').format(d);

  static String relative(DateTime? d, {bool ar = true}) {
    if (d == null) return '';
    final diff = DateTime.now().difference(d);
    if (diff.inMinutes < 1) return ar ? 'دلوقتي' : 'now';
    if (diff.inMinutes < 60) {
      return ar ? 'من ${diff.inMinutes} دقيقة' : '${diff.inMinutes}m ago';
    }
    if (diff.inHours < 24) {
      return ar ? 'من ${diff.inHours} ساعة' : '${diff.inHours}h ago';
    }
    if (diff.inDays < 7) {
      return ar ? 'من ${diff.inDays} يوم' : '${diff.inDays}d ago';
    }
    return day(d);
  }

  static bool sameMonth(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month;
}
