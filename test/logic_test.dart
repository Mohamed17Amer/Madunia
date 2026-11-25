// Unit tests for the pure logic (no Firebase calls).
// Run: flutter test
import 'package:flutter_test/flutter_test.dart';
import 'package:madunia/core/models/app_user.dart';
import 'package:madunia/core/models/bill_item.dart';
import 'package:madunia/core/models/inquiry.dart';
import 'package:madunia/core/models/receipt.dart';
import 'package:madunia/core/models/records.dart';
import 'package:madunia/core/models/recurring_template.dart';
import 'package:madunia/core/services/auth_service.dart';
import 'package:madunia/core/services/ledger_repo.dart';
import 'package:madunia/core/utils/arabic.dart';
import 'package:madunia/core/utils/dates.dart';
import 'package:madunia/core/utils/launch.dart';
import 'package:madunia/core/utils/money.dart';
import 'package:madunia/core/utils/usernames.dart';
import 'package:madunia/features/developers/developers_pages.dart';

void main() {
  group('Money', () {
    test('parses Arabic digits and separators', () {
      expect(Money.parse('١٬٢٥٠'), 1250);
      expect(Money.parse('1,500.5'), 1500.5);
      expect(Money.parse('٣٫٥'), 3.5);
      expect(Money.parse(''), isNull);
      expect(Money.parse(null), isNull);
    });

    test('split adds up exactly', () {
      final parts = Money.split(100, 3);
      expect(parts.length, 3);
      expect(parts.fold<double>(0, (s, e) => s + e), closeTo(100, 0.001));
      expect(parts.first, 33.34);
      expect(Money.split(10, 0), isEmpty);
    });
  });

  group('BillItem (v1 documents still parse)', () {
    test('old debit item without v2 fields', () {
      final it = BillItem.fromMap(
        {'recordName': 'إيجار شهر 9', 'recordMoneyValue': 1500, 'status': 'Pending'},
        'a',
        'u1',
      );
      expect(it.status, 'pending');
      expect(it.isOwed, isTrue);
      expect(it.remaining, 1500);
      expect(it.category, BillCategory.rent); // guessed from the name
    });

    test('partial payment reduces remaining', () {
      final it = BillItem.fromMap(
        {'recordName': 'باقة النت', 'recordMoneyValue': 300, 'status': 'pending', 'paidAmount': 120},
        'b',
        'u1',
      );
      expect(it.remaining, 180);
      expect(it.category, BillCategory.internet);
    });

    test('paid and cancelled owe nothing', () {
      final paid = BillItem.fromMap({'recordMoneyValue': 50, 'status': 'paid'}, 'c', 'u');
      final cancelled = BillItem.fromMap({'recordMoneyValue': 50, 'status': 'cancelled'}, 'd', 'u');
      expect(paid.remaining, 0);
      expect(cancelled.remaining, 0);
    });

    test('v1 "unpaid" and "overdue" count as owed', () {
      for (final s in ['unpaid', 'overdue']) {
        final it = BillItem.fromMap({'recordMoneyValue': 10, 'status': s}, 'x', 'u');
        expect(it.isOwed, isTrue, reason: s);
      }
    });

    test('monthYear from v1 additionalFields becomes month', () {
      final it = BillItem.fromMap({
        'recordName': 'x',
        'recordMoneyValue': 1,
        'additionalFields': {'monthYear': '2025-09', 'templateId': 't1'},
      }, 'e', 'u');
      expect(it.month, '2025-09');
      expect(it.templateId, 't1');
    });
  });

  group('RecurringTemplate', () {
    test('each / split / per-user amounts', () {
      const each = RecurringTemplate(id: '1', recordName: 'rent', recordMoneyValue: 1000);
      expect(each.amountFor('u', 4), 1000);

      const split = RecurringTemplate(
        id: '2',
        recordName: 'net',
        recordMoneyValue: 400,
        splitMode: SplitMode.splitTotal,
      );
      expect(split.amountFor('u', 4), 100);

      const custom = RecurringTemplate(
        id: '3',
        recordName: 'rent',
        recordMoneyValue: 1000,
        perUserAmounts: {'big_room': 1400},
      );
      expect(custom.amountFor('big_room', 3), 1400);
      expect(custom.amountFor('other', 3), 1000);
    });

    test('v1 template defaults', () {
      final t = RecurringTemplate.fromMap(
        {'recordName': 'إيجار', 'recordMoneyValue': 900, 'isActive': true},
        'old',
      );
      expect(t.applyToAllUsers, isTrue);
      expect(t.apartmentId, isNull);
      expect(t.dayOfMonth, 1);
    });
  });

  group('AppUser', () {
    test('v1 user parses as resident with safe defaults', () {
      final u = AppUser.fromMap({
        'uniqueName': 'ahmed',
        'phoneNumber': '010',
        'totalMoneyOwed': 500,
        'totalOwnedMoney': 100,
      }, 'id');
      expect(u.role, UserRole.resident);
      expect(u.active, isTrue);
      expect(u.netDue, 400);
      expect(u.displayName, 'ahmed');
    });

    test('role ranks', () {
      expect(UserRole.platformOwner.rank > UserRole.buildingOwner.rank, isTrue);
      expect(UserRole.buildingOwner.rank > UserRole.manager.rank, isTrue);
      expect(UserRole.manager.rank > UserRole.resident.rank, isTrue);
    });
  });

  test('ledger totals', () {
    final t = LedgerTotals.of([
      LedgerEntry(id: '1', isIncome: true, title: 'rent', amount: 3000, date: DateTime(2026)),
      LedgerEntry(id: '2', isIncome: false, title: 'owner', amount: 2500, date: DateTime(2026)),
    ]);
    expect(t.balance, 500);
  });

  test('Arabic normalize', () {
    expect(Arabic.normalize('أحمد'), Arabic.normalize('احمد'));
    expect(Arabic.normalize('فاطمة'), 'فاطمه');
    expect(Arabic.normalize('مُصطفى'), 'مصطفي');
  });

  test('Egyptian phone to international', () {
    expect(Launch.intlPhone('010 1234 5678'), '201012345678');
    expect(Launch.intlPhone('+201012345678'), '201012345678');
    expect(Launch.intlPhone('00201012345678'), '201012345678');
  });

  test('Dates.ym round trip', () {
    final d = DateTime(2026, 3, 15);
    expect(Dates.ym(d), '2026-03');
    expect(Dates.parseYm('2026-03'), DateTime(2026, 3));
  });

  group('PIN', () {
    test('format', () {
      expect(AuthService.validPin('1234'), isTrue);
      expect(AuthService.validPin('12345678'), isTrue);
      expect(AuthService.validPin('123'), isFalse);
      expect(AuthService.validPin('123456789'), isFalse);
      expect(AuthService.validPin('12a4'), isFalse);
    });

    test('email is case-safe and changes with the version', () {
      final a = AuthService.emailFor('AbC', 0);
      final b = AuthService.emailFor('abc', 0);
      expect(a == b, isFalse);
      expect(a, a.toLowerCase());
      expect(AuthService.emailFor('AbC', 1) == a, isFalse);
    });
  });

  group('Usernames', () {
    test('name + 3 random characters', () {
      final sfx = Usernames.suffix();
      expect(sfx.length, 3);
      expect(RegExp(r'^[a-z2-9]{3}$').hasMatch(sfx), isTrue);
      expect(Usernames.make('Ahmed Ali', 'k7m'), 'ahmedk7m');
    });

    test('Arabic names become Latin letters', () {
      expect(Usernames.base('محمد علي'), 'mhmd');
      expect(Usernames.base('شريف'), 'shryf');
      expect(Usernames.base(''), 'user');
      expect(Usernames.base('!!!'), 'user');
    });

    test('max 12 letters before the suffix', () {
      expect(Usernames.base('abcdefghijklmnopq').length, 12);
    });
  });

  group('Inquiry', () {
    test('parses messages and status', () {
      final i = Inquiry.fromMap({
        'userId': 'u1',
        'userName': 'Ahmed',
        'topic': 'bill',
        'subject': 'Rent',
        'status': 'answered',
        'messages': [
          {'byId': 'u1', 'byName': 'Ahmed', 'text': 'Why 1500?'},
          {'byId': 'm1', 'byName': 'Mgr', 'text': 'Big room', 'fromManager': true},
        ],
      }, 'i1');
      expect(i.messages.length, 2);
      expect(i.messages.last.fromManager, isTrue);
      expect(i.lastText, 'Big room');
      expect(i.isOpen, isFalse);
    });
  });

  test('developer links', () {
    expect(DevLink.parse('github:mohamed')!.url, 'https://github.com/mohamed');
    expect(DevLink.parse('linkedin:@ali')!.url, 'https://www.linkedin.com/in/ali');
    expect(DevLink.parse('example.com')!.url, 'https://example.com');
    expect(DevLink.parse(''), isNull);
  });

  group('Receipt allocation (ERP style)', () {
    final open = [
      (id: 'rent', name: 'Rent', remaining: 1500.0),
      (id: 'elec', name: 'Electricity', remaining: 120.0),
      (id: 'net', name: 'Internet', remaining: 75.0),
    ];

    test('oldest first, partial on the last one', () {
      final a = allocatePayment(1600, open);
      expect(a.lines.map((e) => e.itemId).toList(), ['rent', 'elec']);
      expect(a.lines.last.amount, 100);
      expect(a.leftover, 0);
    });

    test('extra becomes credit', () {
      final a = allocatePayment(2000, open);
      expect(a.lines.length, 3);
      expect(a.leftover, 305);
    });

    test('no open lines = all credit', () {
      final a = allocatePayment(50, const []);
      expect(a.lines, isEmpty);
      expect(a.leftover, 50);
    });

    test('receipt code', () {
      const r = Receipt(id: 'x', number: 7, userId: 'u', userName: 'n', amount: 1, method: 'cash');
      expect(r.code, 'R-00007');
    });
  });
}
