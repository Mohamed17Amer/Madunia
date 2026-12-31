import 'package:flutter_test/flutter_test.dart';
import 'package:madunia/core/models/apartment.dart';

void main() {
  test('a year never set follows the apartment default', () {
    final a = Apartment.fromMap({'name': 'A', 'shareLedgerWithResidents': false}, 'a');
    expect(a.ledgerYear(2026).visible, false);
    expect(a.ledgerYear(2026).closed, false);
  });

  test('per-year settings are read', () {
    final a = Apartment.fromMap({
      'name': 'A',
      'ledgerYears': {
        '2025': {'closed': true, 'visible': true, 'showDetails': false, 'showTotals': true, 'closedIncome': 100},
        'bad': {'closed': true},
      },
    }, 'a');
    final y = a.ledgerYear(2025);
    expect(y.closed, true);
    expect(y.showDetails, false);
    expect(y.residentSees, true);
    expect(y.closedIncome, 100);
    expect(a.ledgerYears.length, 1);
  });

  test('visible but nothing to show = hidden', () {
    const y = LedgerYear(visible: true, showDetails: false, showTotals: false);
    expect(y.residentSees, false);
  });
}
