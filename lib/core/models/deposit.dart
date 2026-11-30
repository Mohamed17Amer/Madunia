import '../firebase/refs.dart';

/// `apartments/{id}/deposits/{id}` — a person's security deposit
/// ("فلوس التأمين"). Only the apartment's manager / owners see these.
class Deposit {
  final String id;
  final String userId;
  final String userName;
  final double amount;
  final DateTime? paidOn;
  final String method;
  final String note;
  /// Money given back (0 = still all held).
  final double refunded;
  /// Kept for damages / unpaid bills.
  final double deducted;
  final String deductionNote;
  final DateTime? closedAt;
  final DateTime? createdAt;

  const Deposit({
    required this.id,
    required this.userId,
    required this.userName,
    required this.amount,
    this.paidOn,
    this.method = 'cash',
    this.note = '',
    this.refunded = 0,
    this.deducted = 0,
    this.deductionNote = '',
    this.closedAt,
    this.createdAt,
  });

  double get held => (amount - refunded - deducted).clamp(0, double.infinity).toDouble();
  bool get closed => closedAt != null || held <= 0.009;

  factory Deposit.fromMap(Map<String, dynamic> m, String id) => Deposit(
    id: id,
    userId: F.str(m['userId']),
    userName: F.str(m['userName']),
    amount: F.dbl(m['amount']),
    paidOn: F.date(m['paidOn']),
    method: F.str(m['method'], 'cash'),
    note: F.str(m['note']),
    refunded: F.dbl(m['refunded']),
    deducted: F.dbl(m['deducted']),
    deductionNote: F.str(m['deductionNote']),
    closedAt: F.date(m['closedAt']),
    createdAt: F.date(m['createdAt']),
  );
}
