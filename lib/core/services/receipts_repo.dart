import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';
import '../models/apartment.dart';
import '../models/app_user.dart';
import '../models/bill_item.dart';
import '../models/receipt.dart';
import '../utils/money.dart';
import 'activity_repo.dart';
import 'ledger_repo.dart';
import 'notifications_repo.dart';
import 'users_repo.dart';

/// Numbered receipts (ERP style): one payment → many lines, extra → credit,
/// one ledger income per receipt, and a receipt can be voided (reversed).
class ReceiptsRepo {
  const ReceiptsRepo();
  static const _users = UsersRepo();
  static const _ledger = LedgerRepo();
  static const _activity = ActivityRepo();
  static const _notify = NotificationsRepo();

  CollectionReference<Map<String, dynamic>> _col(String aptId) =>
      Refs.apartment(aptId).collection('receipts');

  Stream<List<Receipt>> watch(String aptId, {String? userId}) {
    Query<Map<String, dynamic>> q = _col(aptId);
    if (userId != null) q = q.where('userId', isEqualTo: userId);
    return q.snapshots().map((s) {
      final list = s.docs.map((d) => Receipt.fromMap(d.data(), d.id)).toList();
      list.sort((a, b) => b.number.compareTo(a.number));
      return list;
    });
  }

  Stream<Receipt?> watchOne(String aptId, String id) =>
      _col(aptId).doc(id).snapshots().map((d) {
        final data = d.data();
        return data == null ? null : Receipt.fromMap(data, d.id);
      });

  /// Open debit lines of [userId], oldest first.
  Future<List<BillItem>> openLines(String userId) async {
    final s = await Refs.debitCol(userId).get();
    final list = s.docs
        .map((d) => BillItem.fromMap(d.data(), d.id, userId))
        .where((i) => i.remaining > 0.009)
        .toList();
    list.sort((a, b) => (a.dueDate ?? a.sortDate).compareTo(b.dueDate ?? b.sortDate));
    return list;
  }

  /// Takes the next receipt number of the apartment (transaction, no gaps
  /// from two phones at once).
  Future<int> _nextNumber(String aptId) => Refs.db.runTransaction((tx) async {
    final ref = Refs.apartment(aptId);
    final snap = await tx.get(ref);
    final n = F.integer(snap.data()?['receiptSeq']) + 1;
    tx.set(ref, {
      'receiptSeq': n,
      // the old-version apartment may have no document yet
      if (!snap.exists) 'name': 'الشقة الأساسية',
      if (!snap.exists) 'rules': Apartment.defaultRules,
    }, SetOptions(merge: true));
    return n;
  });

  /// Collects [amount] from [resident]. [itemIds] = which lines (in order);
  /// null = all open lines, oldest first. Returns the receipt id.
  Future<String> collect({
    required AppUser actor,
    required String apartmentId,
    required String residentId,
    required String residentName,
    required double amount,
    required String method,
    List<String>? itemIds,
    String reference = '',
    String note = '',
    String? attachmentId,
    bool addIncome = true,
  }) async {
    var open = await openLines(residentId);
    if (itemIds != null) {
      final byId = {for (final i in open) i.id: i};
      open = [for (final id in itemIds) ?byId[id]];
    }
    final alloc = allocatePayment(amount, [
      for (final i in open) (id: i.id, name: i.recordName, remaining: i.remaining),
    ]);
    final number = await _nextNumber(apartmentId);
    final receiptRef = _col(apartmentId).doc();
    final code = 'R-${number.toString().padLeft(5, '0')}';

    final batch = Refs.db.batch();
    final byId = {for (final i in open) i.id: i};
    for (final l in alloc.lines) {
      final it = byId[l.itemId]!;
      final newPaid = it.paidAmount + l.amount;
      final full = newPaid + 0.009 >= it.recordMoneyValue;
      batch.update(Refs.debitCol(residentId).doc(it.id), {
        'paidAmount': full ? it.recordMoneyValue : newPaid,
        'status': full ? ItemStatus.paid : ItemStatus.pending,
        'paymentState': PaymentState.none,
        'paymentMethod': method,
        'paidAt': FieldValue.serverTimestamp(),
        'lastReceiptId': receiptRef.id,
        'updatedByName': actor.displayName,
      });
    }
    String? creditId;
    if (alloc.leftover > 0.009) {
      final c = Refs.ownedCol(residentId).doc();
      creditId = c.id;
      batch.set(c, {
        'recordName': 'رصيد زيادة من سند $code',
        'recordMoneyValue': alloc.leftover,
        'status': ItemStatus.pending,
        'paymentState': PaymentState.none,
        'paidAmount': 0.0,
        'category': BillCategory.other.key,
        'apartmentId': apartmentId,
        'createdById': actor.id,
        'createdByName': actor.displayName,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    batch.set(receiptRef, {
      'number': number,
      'userId': residentId,
      'userName': residentName,
      'amount': amount,
      'method': method,
      'reference': reference.trim(),
      'note': note.trim(),
      'lines': alloc.lines.map((e) => e.toMap()).toList(),
      'creditAdded': alloc.leftover,
      'creditItemId': creditId,
      'attachmentId': attachmentId,
      'createdById': actor.id,
      'createdByName': actor.displayName,
      'createdAt': FieldValue.serverTimestamp(),
      'voided': false,
    });
    await batch.commit();
    await _users.recalcTotals(residentId);

    if (addIncome) {
      await _ledger.add(apartmentId, actor, {
        'type': 'income',
        'title': 'سند قبض $code - $residentName',
        'amount': amount,
        'category': alloc.lines.length == 1
            ? (byId[alloc.lines.first.itemId]?.category.key ?? 'other')
            : 'other',
        'date': Timestamp.now(),
        'linkedUserId': residentId,
        'note': method,
      });
    }
    await _activity.log(apartmentId, actor, 'receipt_created', '$code $residentName ${Money.format(amount)}');
    await _notify.send(
      userIds: [residentId],
      title: 'تم استلام دفعة $code',
      body: Money.format(amount),
      type: 'payment',
      apartmentId: apartmentId,
      from: actor,
    );
    return receiptRef.id;
  }

  /// Reverses a receipt: lines go back to unpaid by the same amounts, the
  /// extra credit is removed, and an expense entry cancels the income.
  Future<void> voidReceipt({
    required AppUser actor,
    required String apartmentId,
    required Receipt r,
    required String reason,
  }) async {
    if (r.voided) return;
    final batch = Refs.db.batch();
    for (final l in r.lines) {
      final snap = await Refs.debitCol(r.userId).doc(l.itemId).get();
      final data = snap.data();
      if (data == null) continue;
      final it = BillItem.fromMap(data, snap.id, r.userId);
      final paid = (it.paidAmount - l.amount).clamp(0.0, it.recordMoneyValue);
      batch.update(snap.reference, {
        'paidAmount': paid,
        'status': ItemStatus.pending,
        'paymentState': PaymentState.none,
        if (paid <= 0.009) 'paidAt': null,
      });
    }
    if (r.creditItemId != null) {
      batch.delete(Refs.ownedCol(r.userId).doc(r.creditItemId));
    }
    batch.update(_col(apartmentId).doc(r.id), {
      'voided': true,
      'voidReason': reason.trim(),
      'voidedByName': actor.displayName,
      'voidedAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
    await _users.recalcTotals(r.userId);
    await _ledger.add(apartmentId, actor, {
      'type': 'expense',
      'title': 'إلغاء سند ${r.code} - ${r.userName}',
      'amount': r.amount,
      'category': 'other',
      'date': Timestamp.now(),
      'linkedUserId': r.userId,
      'note': reason.trim(),
    });
    await _activity.log(apartmentId, actor, 'receipt_voided', '${r.code} ${reason.trim()}');
  }
}
