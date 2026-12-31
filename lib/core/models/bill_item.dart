import '../firebase/refs.dart';

/// Status strings. v1 used 'pending' (and counted 'unpaid'/'overdue' as owed).
class ItemStatus {
  ItemStatus._();
  static const pending = 'pending';
  static const paid = 'paid';
  static const cancelled = 'cancelled';

  /// Same set v1 used to compute `totalMoneyOwed`.
  static const owed = {'pending', 'unpaid', 'overdue'};
}

/// Payment flow on top of the status (v2, optional field `paymentState`).
class PaymentState {
  PaymentState._();
  static const none = 'none';
  static const claimed = 'claimed'; // resident says "I paid", waiting for manager
  static const rejected = 'rejected';
}

enum BillCategory {
  rent,
  electricity,
  internet,
  water,
  gas,
  phone,
  cleaning,
  maintenance,
  furniture,
  other,
}

extension BillCategoryX on BillCategory {
  String get key => name;
  static BillCategory parse(Object? v) => BillCategory.values.firstWhere(
    (c) => c.name == v?.toString(),
    orElse: () => BillCategory.other,
  );
}

/// One line on a resident's bill: `users/{uid}/debitItems/{id}` or, for
/// credits, `users/{uid}/ownedItems/{id}`.
class BillItem {
  final String id;
  final String userId;
  final String recordName;
  final double recordMoneyValue;
  final String status;
  final DateTime? createdAt;
  final Map<String, dynamic> additionalFields;

  // v2 (all optional)
  final BillCategory category;
  final DateTime? dueDate;
  final int? colorValue;
  final String note;
  final double paidAmount;
  final DateTime? paidAt;
  final String paymentMethod;
  final String paymentState;
  final String? apartmentId;
  final String? month; // 'yyyy-MM'
  final String? templateId;
  final int attachmentsCount;
  final String createdByName;
  /// '' for normal lines, 'subscription' for the monthly subscription share.
  final String kind;

  const BillItem({
    required this.id,
    required this.userId,
    required this.recordName,
    required this.recordMoneyValue,
    this.status = ItemStatus.pending,
    this.createdAt,
    this.additionalFields = const {},
    this.category = BillCategory.other,
    this.dueDate,
    this.colorValue,
    this.note = '',
    this.paidAmount = 0,
    this.paidAt,
    this.paymentMethod = '',
    this.paymentState = PaymentState.none,
    this.apartmentId,
    this.month,
    this.templateId,
    this.attachmentsCount = 0,
    this.createdByName = '',
    this.kind = '',
  });

  factory BillItem.fromMap(Map<String, dynamic> m, String id, String userId) {
    final extra = F.map(m['additionalFields']);
    return BillItem(
      id: id,
      userId: userId,
      recordName: F.str(m['recordName']),
      recordMoneyValue: F.dbl(m['recordMoneyValue']),
      status: F.str(m['status'], ItemStatus.pending).toLowerCase(),
      createdAt: F.date(m['createdAt']),
      additionalFields: extra,
      category: BillCategoryX.parse(m['category'] ?? _guessCategory(m)),
      dueDate: F.date(m['dueDate']),
      colorValue: m['colorValue'] is int ? m['colorValue'] as int : null,
      note: F.str(m['note']),
      paidAmount: F.dbl(m['paidAmount']),
      paidAt: F.date(m['paidAt']),
      paymentMethod: F.str(m['paymentMethod']),
      paymentState: F.str(m['paymentState'], PaymentState.none),
      apartmentId: F.strOrNull(m['apartmentId']),
      month: F.strOrNull(m['month']) ?? F.strOrNull(extra['monthYear']),
      templateId: F.strOrNull(m['templateId']) ?? F.strOrNull(extra['templateId']),
      attachmentsCount: F.integer(m['attachmentsCount']),
      createdByName: F.str(m['createdByName']),
      kind: F.str(m['kind']),
    );
  }

  /// v1 items have no category: guess from the name so old rent shows as rent.
  static String? _guessCategory(Map<String, dynamic> m) {
    final n = F.str(m['recordName']).toLowerCase();
    if (n.contains('ايجار') || n.contains('إيجار') || n.contains('rent')) {
      return 'rent';
    }
    if (n.contains('كهرب') || n.contains('electric')) return 'electricity';
    if (n.contains('انترنت') || n.contains('إنترنت') || n.contains('باقة') ||
        n.contains('internet') || n.contains('wifi')) {
      return 'internet';
    }
    if (n.contains('مياه') || n.contains('ميه') || n.contains('water')) {
      return 'water';
    }
    if (n.contains('غاز') || n.contains('gas')) return 'gas';
    if (n.contains('تليفون') || n.contains('phone')) return 'phone';
    return null;
  }

  bool get isPaid => status == ItemStatus.paid;
  bool get isCancelled => status == ItemStatus.cancelled;
  bool get isOwed => ItemStatus.owed.contains(status);
  bool get isClaimed => isOwed && paymentState == PaymentState.claimed;

  /// What is still unpaid on this line (supports partial payments).
  double get remaining {
    if (!isOwed) return 0;
    final r = recordMoneyValue - paidAmount;
    return r < 0 ? 0 : r;
  }

  bool get isOverdue =>
      isOwed && dueDate != null && dueDate!.isBefore(DateTime.now());

  DateTime get sortDate => createdAt ?? dueDate ?? DateTime(2000);
}
