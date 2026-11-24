import '../firebase/refs.dart';
import 'bill_item.dart';

/// How a recurring amount reaches each resident.
class SplitMode {
  SplitMode._();
  static const each = 'each'; // every target pays `recordMoneyValue`
  static const splitTotal = 'split'; // total divided equally on targets
}

/// A document in the v1 collection `monthlyDebits`, extended in v2.
class RecurringTemplate {
  final String id;
  final String recordName;
  final double recordMoneyValue;
  final String status;
  final bool isActive;
  final bool applyToAllUsers;
  final List<String> specificUserIds;
  final DateTime? createdAt;

  // v2
  final String? apartmentId;
  final BillCategory category;
  final int dayOfMonth;
  final String splitMode;
  final Map<String, double> perUserAmounts;
  final int? colorValue;
  final String? lastRunMonth;
  final String note;

  const RecurringTemplate({
    required this.id,
    required this.recordName,
    required this.recordMoneyValue,
    this.status = ItemStatus.pending,
    this.isActive = true,
    this.applyToAllUsers = true,
    this.specificUserIds = const [],
    this.createdAt,
    this.apartmentId,
    this.category = BillCategory.rent,
    this.dayOfMonth = 1,
    this.splitMode = SplitMode.each,
    this.perUserAmounts = const {},
    this.colorValue,
    this.lastRunMonth,
    this.note = '',
  });

  factory RecurringTemplate.fromMap(Map<String, dynamic> m, String id) {
    final per = <String, double>{};
    F.map(m['perUserAmounts']).forEach((k, v) => per[k] = F.dbl(v));
    return RecurringTemplate(
      id: id,
      recordName: F.str(m['recordName']),
      recordMoneyValue: F.dbl(m['recordMoneyValue']),
      status: F.str(m['status'], ItemStatus.pending),
      isActive: F.boolean(m['isActive'], true),
      applyToAllUsers: F.boolean(m['applyToAllUsers'], true),
      specificUserIds: F.strList(m['specificUserIds']),
      createdAt: F.date(m['createdAt']),
      apartmentId: F.strOrNull(m['apartmentId']),
      category: BillCategoryX.parse(m['category'] ?? 'rent'),
      dayOfMonth: F.integer(m['dayOfMonth'], 1).clamp(1, 28),
      splitMode: F.str(m['splitMode'], SplitMode.each),
      perUserAmounts: per,
      colorValue: m['colorValue'] is int ? m['colorValue'] as int : null,
      lastRunMonth: F.strOrNull(m['lastRunMonth']),
      note: F.str(m['note']),
    );
  }

  /// Amount for one resident among [targetCount] targets.
  double amountFor(String userId, int targetCount) {
    final custom = perUserAmounts[userId];
    if (custom != null && custom > 0) return custom;
    if (splitMode == SplitMode.splitTotal && targetCount > 0) {
      return (recordMoneyValue / targetCount * 100).roundToDouble() / 100;
    }
    return recordMoneyValue;
  }
}
