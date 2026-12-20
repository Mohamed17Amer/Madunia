import 'package:flutter_test/flutter_test.dart';
import 'package:madunia/core/building/building_math.dart';
import 'package:madunia/core/models/building_admin.dart';

Lease _lease({double inc = 10, int every = 12}) => Lease(
  id: 'L1',
  aptId: 'a1',
  aptName: 'شقة 1',
  tenantName: 'أحمد',
  start: DateTime(2025, 3, 15),
  end: DateTime(2027, 3, 14),
  rent: 1000,
  dueDay: 5,
  increasePct: inc,
  increaseEvery: every,
);

void main() {
  test('rent increases every 12 months, compounding', () {
    final l = _lease();
    expect(BMath.rentFor(l, DateTime(2025, 3)), 1000);
    expect(BMath.rentFor(l, DateTime(2026, 2)), 1000);
    expect(BMath.rentFor(l, DateTime(2026, 3)), 1100);
    expect(BMath.rentFor(l, DateTime(2027, 3)), 1210);
    expect(BMath.rentFor(l, DateTime(2025, 1)), 0);
    expect(BMath.rentFor(_lease(inc: 0), DateTime(2027, 1)), 1000);
  });

  test('missing rents are created once per month up to now / the end', () {
    final l = _lease();
    final now = DateTime(2025, 6, 20);
    final m = BMath.missingRents(l, {}, now);
    expect(m.map((r) => BMath.monthKey(r.month)), ['2025-03', '2025-04', '2025-05', '2025-06']);
    expect(m.first.id, 'L1_2025-03');
    expect(m.first.due, DateTime(2025, 3, 5));
    final again = BMath.missingRents(l, m.map((r) => r.id).toSet(), now);
    expect(again, isEmpty);
    expect(BMath.missingRents(l, {}, DateTime(2030)).length, 25); // Mar 2025 .. Mar 2027
  });

  test('fees split adds up exactly', () {
    final units = [
      const UnitInfo(aptId: 'a', area: 100, share: 50),
      const UnitInfo(aptId: 'b', area: 120, share: 30),
      const UnitInfo(aptId: 'c', area: 80, share: 20),
    ];
    for (final mode in ['equal', 'area', 'share']) {
      final p = BMath.split(1000, units, mode);
      expect(p.values.fold(0.0, (a, b) => a + b), closeTo(1000, 0.001), reason: mode);
    }
    expect(BMath.split(1000, units, 'equal')['a'], 333.34);
    expect(BMath.split(1000, units, 'share')['b'], 300);
    expect(BMath.split(900, units, 'area')['c'], 240);
    // no areas → falls back to equal
    expect(BMath.split(90, [const UnitInfo(aptId: 'x'), const UnitInfo(aptId: 'y')], 'area')['x'], 45);
  });

  test('month report', () {
    final now = DateTime(2026, 12, 20);
    final rents = [
      RentBill(id: '1', leaseId: 'L', aptId: 'a', month: DateTime(2026, 12), due: DateTime(2026, 12, 5), amount: 1000, paid: 1000),
      RentBill(id: '2', leaseId: 'M', aptId: 'b', month: DateTime(2026, 12), due: DateTime(2026, 12, 5), amount: 800),
    ];
    final costs = [
      CommonExpense(id: 'e', title: 'بواب', category: 'staff', amount: 500, date: DateTime(2026, 12, 1)),
      CommonExpense(id: 'f', title: 'قديم', amount: 99, date: DateTime(2026, 11, 1)),
    ];
    const fees = MonthFees(month: '2026-12', total: 500, items: {'a': FeeItem(amount: 250, paid: 250), 'b': FeeItem(amount: 250)});
    final r = MonthReport.build('2026-12', rents, fees, costs, now);
    expect(r.rentDue, 1800);
    expect(r.rentCollected, 1000);
    expect(r.feesCollected, 250);
    expect(r.expenses, 500);
    expect(r.balance, 750);
    expect(r.lateRents, 1);
    expect(r.byCategory, {'staff': 500});
  });
}
