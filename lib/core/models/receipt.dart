import '../firebase/refs.dart';

/// One bill line paid (fully or partly) by a receipt.
class ReceiptLine {
  final String itemId;
  final String name;
  final double amount;
  const ReceiptLine({required this.itemId, required this.name, required this.amount});

  factory ReceiptLine.fromMap(Map<String, dynamic> m) => ReceiptLine(
    itemId: F.str(m['itemId']),
    name: F.str(m['name']),
    amount: F.dbl(m['amount']),
  );

  Map<String, dynamic> toMap() => {'itemId': itemId, 'name': name, 'amount': amount};
}

/// `apartments/{id}/receipts/{id}`: a numbered receipt ("سند قبض"), like the
/// sales ERP. One payment can settle many lines; any extra becomes a credit.
class Receipt {
  final String id;
  final int number;
  final String userId;
  final String userName;
  final double amount;
  final String method; // cash | instapay | wallet | bank
  final String reference;
  final String note;
  final List<ReceiptLine> lines;
  final double creditAdded;
  final String? creditItemId;
  final String? attachmentId;
  final String createdById;
  final String createdByName;
  final DateTime? createdAt;
  final bool voided;
  final String voidReason;

  const Receipt({
    required this.id,
    required this.number,
    required this.userId,
    required this.userName,
    required this.amount,
    required this.method,
    this.reference = '',
    this.note = '',
    this.lines = const [],
    this.creditAdded = 0,
    this.creditItemId,
    this.attachmentId,
    this.createdById = '',
    this.createdByName = '',
    this.createdAt,
    this.voided = false,
    this.voidReason = '',
  });

  factory Receipt.fromMap(Map<String, dynamic> m, String id) => Receipt(
    id: id,
    number: F.integer(m['number']),
    userId: F.str(m['userId']),
    userName: F.str(m['userName']),
    amount: F.dbl(m['amount']),
    method: F.str(m['method'], 'cash'),
    reference: F.str(m['reference']),
    note: F.str(m['note']),
    lines: (m['lines'] is List ? m['lines'] as List : const [])
        .whereType<Map>()
        .map((e) => ReceiptLine.fromMap(Map<String, dynamic>.from(e)))
        .toList(),
    creditAdded: F.dbl(m['creditAdded']),
    creditItemId: F.strOrNull(m['creditItemId']),
    attachmentId: F.strOrNull(m['attachmentId']),
    createdById: F.str(m['createdById']),
    createdByName: F.str(m['createdByName']),
    createdAt: F.date(m['createdAt']),
    voided: F.boolean(m['voided']),
    voidReason: F.str(m['voidReason']),
  );

  String get code => 'R-${number.toString().padLeft(5, '0')}';
}

/// Splits [amount] on open lines in the given order (oldest first).
/// Returns the allocations and what is left over (becomes a credit).
({List<ReceiptLine> lines, double leftover}) allocatePayment(
  double amount,
  List<({String id, String name, double remaining})> open,
) {
  var left = (amount * 100).round();
  final out = <ReceiptLine>[];
  for (final o in open) {
    if (left <= 0) break;
    final need = (o.remaining * 100).round();
    if (need <= 0) continue;
    final take = left < need ? left : need;
    out.add(ReceiptLine(itemId: o.id, name: o.name, amount: take / 100));
    left -= take;
  }
  return (lines: out, leftover: left / 100);
}
