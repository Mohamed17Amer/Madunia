import 'package:flutter_test/flutter_test.dart';
import 'package:madunia/core/models/subscription.dart';

void main() {
  final now = DateTime(2027, 1, 10, 12);

  test('places that are not required are never limited', () {
    expect(Subscription.none.status(now), SubStatus.exempt);
    expect(Subscription.none.readOnly(now), false);
    expect(Subscription.none.needsAttention(now), false);
  });

  test('trial, then grace, then read only', () {
    final s = Subscription(required: true, trialEndsAt: DateTime(2027, 1, 15), graceDays: 7);
    expect(s.status(now), SubStatus.trial);
    expect(s.daysLeft(now), 5);
    expect(s.needsAttention(now), true);
    expect(s.status(DateTime(2027, 1, 18)), SubStatus.grace);
    expect(s.readOnly(DateTime(2027, 1, 18)), false);
    expect(s.status(DateTime(2027, 1, 23)), SubStatus.expired);
    expect(s.readOnly(DateTime(2027, 1, 23)), true);
  });

  test('paid period wins over an older trial', () {
    final s = Subscription(required: true, trialEndsAt: DateTime(2027, 1, 1), endsAt: DateTime(2027, 3, 1));
    expect(s.status(now), SubStatus.active);
    expect(s.needsAttention(now), false);
    expect(s.paidOrTrialEnd, DateTime(2027, 3, 1));
  });

  test('required with nothing given = read only right away', () {
    const s = Subscription(required: true, graceDays: 0);
    expect(s.status(now), SubStatus.expired);
  });

  test('reads from Firestore map', () {
    final s = Subscription.fromMap({'required': true, 'planName': 'Basic', 'maxResidents': 4, 'graceDays': 3});
    expect(s.required, true);
    expect(s.planName, 'Basic');
    expect(s.maxResidents, 4);
    expect(s.graceDays, 3);
  });
}
