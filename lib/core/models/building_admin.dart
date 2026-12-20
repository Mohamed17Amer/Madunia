import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';

/// Owner mode ("إدارة العمارة") — everything lives under `buildings/{id}/…`.

/// Extra facts about one apartment of the building (`units/{apartmentId}`).
class UnitInfo {
  final String aptId;
  final double area; // m²
  final double share; // % of the building (for splitting costs)
  final String ownerName;
  final String ownerPhone;
  /// owner (the owner lives there) | tenant (rented) | vacant
  final String occupancy;
  final String elecMeter;
  final String waterMeter;
  final String gasMeter;
  final String notes;

  const UnitInfo({
    required this.aptId,
    this.area = 0,
    this.share = 0,
    this.ownerName = '',
    this.ownerPhone = '',
    this.occupancy = 'owner',
    this.elecMeter = '',
    this.waterMeter = '',
    this.gasMeter = '',
    this.notes = '',
  });

  factory UnitInfo.fromMap(Map<String, dynamic> m, String id) => UnitInfo(
    aptId: id,
    area: F.dbl(m['area']),
    share: F.dbl(m['share']),
    ownerName: F.str(m['ownerName']),
    ownerPhone: F.str(m['ownerPhone']),
    occupancy: F.str(m['occupancy'], 'owner'),
    elecMeter: F.str(m['elecMeter']),
    waterMeter: F.str(m['waterMeter']),
    gasMeter: F.str(m['gasMeter']),
    notes: F.str(m['notes']),
  );

  Map<String, dynamic> toMap() => {
    'area': area,
    'share': share,
    'ownerName': ownerName.trim(),
    'ownerPhone': ownerPhone.trim(),
    'occupancy': occupancy,
    'elecMeter': elecMeter.trim(),
    'waterMeter': waterMeter.trim(),
    'gasMeter': gasMeter.trim(),
    'notes': notes.trim(),
    'updatedAt': FieldValue.serverTimestamp(),
  };
}

/// A rental contract (`leases/{id}`).
class Lease {
  final String id;
  final String aptId;
  final String aptName;
  final String tenantName;
  final String tenantPhone;
  /// the tenant's Madunia account (optional) — they then see "My rent"
  final String? tenantUserId;
  final DateTime start;
  final DateTime end;
  final double rent; // monthly rent at the start
  final int dueDay; // day of the month the rent is due
  final double increasePct; // e.g. 10 = +10 %
  final int increaseEvery; // months between increases (0 = never)
  final double deposit;
  final bool active;
  final String notes;

  const Lease({
    required this.id,
    required this.aptId,
    this.aptName = '',
    required this.tenantName,
    this.tenantPhone = '',
    this.tenantUserId,
    required this.start,
    required this.end,
    required this.rent,
    this.dueDay = 1,
    this.increasePct = 0,
    this.increaseEvery = 12,
    this.deposit = 0,
    this.active = true,
    this.notes = '',
  });

  factory Lease.fromMap(Map<String, dynamic> m, String id) => Lease(
    id: id,
    aptId: F.str(m['aptId']),
    aptName: F.str(m['aptName']),
    tenantName: F.str(m['tenantName']),
    tenantPhone: F.str(m['tenantPhone']),
    tenantUserId: F.strOrNull(m['tenantUserId']),
    start: F.date(m['start']) ?? DateTime.now(),
    end: F.date(m['end']) ?? DateTime.now(),
    rent: F.dbl(m['rent']),
    dueDay: F.integer(m['dueDay'], 1).clamp(1, 28),
    increasePct: F.dbl(m['increasePct']),
    increaseEvery: F.integer(m['increaseEvery'], 12),
    deposit: F.dbl(m['deposit']),
    active: F.boolean(m['active'], true),
    notes: F.str(m['notes']),
  );

  Map<String, dynamic> toMap() => {
    'aptId': aptId,
    'aptName': aptName,
    'tenantName': tenantName.trim(),
    'tenantPhone': tenantPhone.trim(),
    'tenantUserId': tenantUserId,
    'start': Timestamp.fromDate(start),
    'end': Timestamp.fromDate(end),
    'rent': rent,
    'dueDay': dueDay,
    'increasePct': increasePct,
    'increaseEvery': increaseEvery,
    'deposit': deposit,
    'active': active,
    'notes': notes.trim(),
    'updatedAt': FieldValue.serverTimestamp(),
  };

  int daysLeft(DateTime now) => end.difference(DateTime(now.year, now.month, now.day)).inDays;
}

/// One month's rent of a lease (`rents/{leaseId_YYYY-MM}`).
class RentBill {
  final String id;
  final String leaseId;
  final String aptId;
  final String aptName;
  final String tenantName;
  final DateTime month; // first day of the month
  final DateTime due;
  final double amount;
  final double paid;
  final DateTime? paidAt;
  final String method;

  const RentBill({
    required this.id,
    required this.leaseId,
    required this.aptId,
    this.aptName = '',
    this.tenantName = '',
    required this.month,
    required this.due,
    required this.amount,
    this.paid = 0,
    this.paidAt,
    this.method = '',
  });

  double get left => (amount - paid) < 0.005 ? 0 : amount - paid;
  bool get isPaid => left == 0;
  bool isLate(DateTime now) => !isPaid && now.isAfter(due.add(const Duration(days: 1)));

  factory RentBill.fromMap(Map<String, dynamic> m, String id) => RentBill(
    id: id,
    leaseId: F.str(m['leaseId']),
    aptId: F.str(m['aptId']),
    aptName: F.str(m['aptName']),
    tenantName: F.str(m['tenantName']),
    month: F.date(m['month']) ?? DateTime.now(),
    due: F.date(m['due']) ?? DateTime.now(),
    amount: F.dbl(m['amount']),
    paid: F.dbl(m['paid']),
    paidAt: F.date(m['paidAt']),
    method: F.str(m['method']),
  );

  Map<String, dynamic> toMap() => {
    'leaseId': leaseId,
    'aptId': aptId,
    'aptName': aptName,
    'tenantName': tenantName,
    'month': Timestamp.fromDate(month),
    'due': Timestamp.fromDate(due),
    'amount': amount,
    'paid': paid,
    'paidAt': F.ts(paidAt),
    'method': method,
  };
}

/// A shared building cost (`expenses/{id}`): guard, stairs electricity, cleaning…
class CommonExpense {
  final String id;
  final String title;
  /// staff | electricity | water | cleaning | elevator | maintenance | other
  final String category;
  final double amount;
  final DateTime date;
  final String note;

  const CommonExpense({required this.id, required this.title, this.category = 'other', required this.amount, required this.date, this.note = ''});

  factory CommonExpense.fromMap(Map<String, dynamic> m, String id) => CommonExpense(
    id: id,
    title: F.str(m['title']),
    category: F.str(m['category'], 'other'),
    amount: F.dbl(m['amount']),
    date: F.date(m['date']) ?? DateTime.now(),
    note: F.str(m['note']),
  );

  Map<String, dynamic> toMap() => {
    'title': title.trim(),
    'category': category,
    'amount': amount,
    'date': Timestamp.fromDate(date),
    'note': note.trim(),
    'createdAt': FieldValue.serverTimestamp(),
  };
}

/// One apartment's share of a month's building fees.
class FeeItem {
  final String aptName;
  final double amount;
  final double paid;
  final DateTime? paidAt;
  const FeeItem({this.aptName = '', required this.amount, this.paid = 0, this.paidAt});

  double get left => (amount - paid) < 0.005 ? 0 : amount - paid;
  bool get isPaid => left == 0;

  factory FeeItem.fromMap(Map<String, dynamic> m) =>
      FeeItem(aptName: F.str(m['aptName']), amount: F.dbl(m['amount']), paid: F.dbl(m['paid']), paidAt: F.date(m['paidAt']));
  Map<String, dynamic> toMap() => {'aptName': aptName, 'amount': amount, 'paid': paid, 'paidAt': F.ts(paidAt)};
}

/// Building fees of one month (`fees/{YYYY-MM}`), split from the month's costs.
class MonthFees {
  final String month; // YYYY-MM
  /// equal | area | share
  final String mode;
  final double total;
  final Map<String, FeeItem> items; // by apartment id

  const MonthFees({required this.month, this.mode = 'equal', required this.total, this.items = const {}});

  double get collected => items.values.fold(0.0, (s, i) => s + i.paid);
  double get left => items.values.fold(0.0, (s, i) => s + i.left);

  factory MonthFees.fromMap(Map<String, dynamic> m, String id) => MonthFees(
    month: id,
    mode: F.str(m['mode'], 'equal'),
    total: F.dbl(m['total']),
    items: {for (final e in F.map(m['items']).entries) e.key: FeeItem.fromMap(F.map(e.value))},
  );

  Map<String, dynamic> toMap() => {
    'mode': mode,
    'total': total,
    'items': {for (final e in items.entries) e.key: e.value.toMap()},
    'updatedAt': FieldValue.serverTimestamp(),
  };
}

/// Regular upkeep with a due date (`maint/{id}`): elevator check, water tank…
class MaintTask {
  final String id;
  final String title;
  final int everyDays;
  final DateTime? lastDone;
  final DateTime nextDue;
  final String vendorName;
  final String vendorPhone;
  final double lastCost;
  final String notes;
  final List<Map<String, dynamic>> history; // {date, cost, note}

  const MaintTask({
    required this.id,
    required this.title,
    this.everyDays = 30,
    this.lastDone,
    required this.nextDue,
    this.vendorName = '',
    this.vendorPhone = '',
    this.lastCost = 0,
    this.notes = '',
    this.history = const [],
  });

  int daysLeft(DateTime now) => nextDue.difference(DateTime(now.year, now.month, now.day)).inDays;

  factory MaintTask.fromMap(Map<String, dynamic> m, String id) => MaintTask(
    id: id,
    title: F.str(m['title']),
    everyDays: F.integer(m['everyDays'], 30),
    lastDone: F.date(m['lastDone']),
    nextDue: F.date(m['nextDue']) ?? DateTime.now(),
    vendorName: F.str(m['vendorName']),
    vendorPhone: F.str(m['vendorPhone']),
    lastCost: F.dbl(m['lastCost']),
    notes: F.str(m['notes']),
    history: [for (final h in (m['history'] as List? ?? const [])) if (h is Map) Map<String, dynamic>.from(h)],
  );

  Map<String, dynamic> toMap() => {
    'title': title.trim(),
    'everyDays': everyDays,
    'lastDone': F.ts(lastDone),
    'nextDue': Timestamp.fromDate(nextDue),
    'vendorName': vendorName.trim(),
    'vendorPhone': vendorPhone.trim(),
    'lastCost': lastCost,
    'notes': notes.trim(),
    'history': history,
  };
}

/// Building staff (`staff/{id}`): guard (bawab), cleaner…
class StaffMember {
  final String id;
  final String name;
  final String phone;
  final String job;
  final double salary;
  final int payDay;
  final bool active;
  final List<Map<String, dynamic>> payments; // {date, amount, kind: salary|advance|bonus, note}
  final List<Map<String, dynamic>> leaves; // {from, to, note}

  const StaffMember({
    required this.id,
    required this.name,
    this.phone = '',
    this.job = '',
    this.salary = 0,
    this.payDay = 1,
    this.active = true,
    this.payments = const [],
    this.leaves = const [],
  });

  factory StaffMember.fromMap(Map<String, dynamic> m, String id) => StaffMember(
    id: id,
    name: F.str(m['name']),
    phone: F.str(m['phone']),
    job: F.str(m['job']),
    salary: F.dbl(m['salary']),
    payDay: F.integer(m['payDay'], 1),
    active: F.boolean(m['active'], true),
    payments: [for (final h in (m['payments'] as List? ?? const [])) if (h is Map) Map<String, dynamic>.from(h)],
    leaves: [for (final h in (m['leaves'] as List? ?? const [])) if (h is Map) Map<String, dynamic>.from(h)],
  );

  Map<String, dynamic> toMap() => {
    'name': name.trim(),
    'phone': phone.trim(),
    'job': job.trim(),
    'salary': salary,
    'payDay': payDay,
    'active': active,
    'payments': payments,
    'leaves': leaves,
  };
}
