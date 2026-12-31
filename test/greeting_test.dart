import 'package:flutter_test/flutter_test.dart';
import 'package:madunia/core/models/greeting.dart';

void main() {
  test('greeting window and audience', () {
    final g = Greeting.fromMap({
      'scope': 'apartment', 'apartmentId': 'a1', 'season': 'ramadan', 'title': 't', 'message': 'm',
      'startsAt': DateTime(2027, 2, 17), 'endsAt': DateTime(2027, 2, 20, 23, 59),
    }, 'g1');
    expect(g.liveAt(DateTime(2027, 2, 16)), isFalse);
    expect(g.liveAt(DateTime(2027, 2, 18)), isTrue);
    expect(g.liveAt(DateTime(2027, 2, 21)), isFalse);
    expect(g.isFor('a1'), isTrue);
    expect(g.isFor('a2'), isFalse);
    final p = Greeting.fromMap({'scope': 'platform', 'active': false}, 'g2');
    expect(p.isFor(null), isTrue);
    expect(p.liveAt(DateTime(2027)), isFalse);
    expect(seasonEmoji('eid_adha'), '🐑');
  });
}
