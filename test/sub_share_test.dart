import 'package:flutter_test/flutter_test.dart';
import 'package:madunia/core/models/bill_item.dart';
import 'package:madunia/core/models/subscription.dart';
import 'package:madunia/core/services/sub_share_service.dart';

void main() {
  test('shares add up exactly and differ by at most 1', () {
    final s = SubShareService.shares(100, ['c', 'a', 'b']);
    expect(s.values.reduce((a, b) => a + b), 100);
    expect(s['a'], 34);
    expect(s['b'], 33);
    expect(s['c'], 33);
    expect(SubShareService.shares(100, []), isEmpty);
  });

  test('monthly fee from plan price and months', () {
    final sub = Subscription.fromMap({'required': true, 'planPrice': 600, 'planMonths': 6});
    expect(sub.monthlyFee, 100);
  });

  test('overdue only after 28th + 7 days and only subscription lines', () {
    final due = DateTime(2027, 1, 28);
    final b = BillItem.fromMap({
      'recordName': 'x', 'recordMoneyValue': 50, 'status': 'pending', 'kind': 'subscription',
      'dueDate': due,
    }, 'sub_202701', 'u1');
    expect(SubShareService.overdue(b, DateTime(2027, 2, 3)), isFalse);
    expect(SubShareService.overdue(b, DateTime(2027, 2, 5)), isTrue);
    final normal = BillItem.fromMap({
      'recordName': 'x', 'recordMoneyValue': 50, 'status': 'pending', 'dueDate': due,
    }, 'n1', 'u1');
    expect(SubShareService.overdue(normal, DateTime(2027, 3, 1)), isFalse);
  });
}
