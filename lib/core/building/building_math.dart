import 'dart:math' as math;

import '../models/building_admin.dart';

/// Pure calculations for owner mode (no Firebase — unit tested).
class BMath {
  BMath._();

  static String monthKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';
  static DateTime monthStart(DateTime d) => DateTime(d.year, d.month);
  static DateTime parseMonth(String key) {
    final p = key.split('-');
    return DateTime(int.parse(p[0]), int.parse(p[1]));
  }

  static int monthsBetween(DateTime from, DateTime to) => (to.year - from.year) * 12 + to.month - from.month;

  static double round2(double v) => (v * 100).roundToDouble() / 100;

  /// Rent of [l] for [month], with the yearly (or every N months) increase.
  static double rentFor(Lease l, DateTime month) {
    final m = monthsBetween(monthStart(l.start), monthStart(month));
    if (m < 0) return 0;
    final steps = l.increaseEvery <= 0 || l.increasePct == 0 ? 0 : m ~/ l.increaseEvery;
    return round2(l.rent * math.pow(1 + l.increasePct / 100, steps));
  }

  /// Months of [l] that are due by [now] (start month → this month, not past the end).
  static List<DateTime> dueMonths(Lease l, DateTime now) {
    final out = <DateTime>[];
    var m = monthStart(l.start);
    final last = monthStart(now).isBefore(monthStart(l.end)) ? monthStart(now) : monthStart(l.end);
    while (!m.isAfter(last)) {
      out.add(m);
      m = DateTime(m.year, m.month + 1);
    }
    return out;
  }

  static String rentId(Lease l, DateTime month) => '${l.id}_${monthKey(month)}';

  /// Rent bills that should exist for [l] by [now] but are missing from [existing].
  static List<RentBill> missingRents(Lease l, Set<String> existing, DateTime now) {
    if (!l.active) return const [];
    return [
      for (final m in dueMonths(l, now))
        if (!existing.contains(rentId(l, m)))
          RentBill(
            id: rentId(l, m),
            leaseId: l.id,
            aptId: l.aptId,
            aptName: l.aptName,
            tenantName: l.tenantName,
            month: m,
            due: DateTime(m.year, m.month, l.dueDay.clamp(1, 28)),
            amount: rentFor(l, m),
          ),
    ];
  }

  /// Splits [total] over apartments: equal, by area (m²) or by share (%).
  /// Works in piasters so the parts always add up exactly to [total].
  static Map<String, double> split(double total, List<UnitInfo> units, String mode) {
    if (units.isEmpty) return {};
    List<double> weights = switch (mode) {
      'area' => units.map((u) => u.area).toList(),
      'share' => units.map((u) => u.share).toList(),
      _ => List.filled(units.length, 1.0),
    };
    if (weights.fold(0.0, (a, b) => a + b) <= 0) weights = List.filled(units.length, 1.0);
    final sum = weights.fold(0.0, (a, b) => a + b);
    final cents = (total * 100).round();
    final raw = [for (final w in weights) cents * w / sum];
    final base = [for (final r in raw) r.floor()];
    var rest = cents - base.fold(0, (a, b) => a + b);
    final order = List.generate(units.length, (i) => i)..sort((a, b) {
        final c = (raw[b] - base[b]).compareTo(raw[a] - base[a]);
        return c != 0 ? c : a.compareTo(b); // ties: first apartment first
      });
    for (final i in order) {
      if (rest <= 0) break;
      base[i]++;
      rest--;
    }
    return {for (var i = 0; i < units.length; i++) units[i].aptId: base[i] / 100};
  }

  static DateTime addDays(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);
}

/// Numbers of one month for the report.
class MonthReport {
  final String month;
  final double rentDue;
  final double rentCollected;
  final double feesDue;
  final double feesCollected;
  final double expenses;
  final Map<String, double> byCategory;
  final int lateRents;

  const MonthReport({
    required this.month,
    required this.rentDue,
    required this.rentCollected,
    required this.feesDue,
    required this.feesCollected,
    required this.expenses,
    required this.byCategory,
    required this.lateRents,
  });

  double get income => rentCollected + feesCollected;
  double get balance => income - expenses;

  static MonthReport build(String month, List<RentBill> rents, MonthFees? fees, List<CommonExpense> expenses, DateTime now) {
    final r = rents.where((x) => BMath.monthKey(x.month) == month).toList();
    final e = expenses.where((x) => BMath.monthKey(x.date) == month).toList();
    final cats = <String, double>{};
    for (final x in e) {
      cats[x.category] = (cats[x.category] ?? 0) + x.amount;
    }
    return MonthReport(
      month: month,
      rentDue: r.fold(0.0, (s, x) => s + x.amount),
      rentCollected: r.fold(0.0, (s, x) => s + x.paid),
      feesDue: fees?.total ?? 0,
      feesCollected: fees?.collected ?? 0,
      expenses: e.fold(0.0, (s, x) => s + x.amount),
      byCategory: cats,
      lateRents: r.where((x) => x.isLate(now)).length,
    );
  }
}
