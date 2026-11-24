import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';
import '../models/app_user.dart';
import '../models/bill_item.dart';
import '../models/records.dart';
import '../utils/money.dart';
import 'activity_repo.dart';
import 'notifications_repo.dart';
import 'receipts_repo.dart';
import 'users_repo.dart';

/// Draft for creating / editing one bill line.
class BillDraft {
  final String recordName;
  final double amount;
  final BillCategory category;
  final DateTime? dueDate;
  final String note;
  final int? colorValue;
  final String? month;

  const BillDraft({
    required this.recordName,
    required this.amount,
    this.category = BillCategory.other,
    this.dueDate,
    this.note = '',
    this.colorValue,
    this.month,
  });

  Map<String, dynamic> toMap() => {
    'recordName': recordName.trim(),
    'recordMoneyValue': amount,
    'category': category.key,
    'dueDate': F.ts(dueDate),
    'note': note.trim(),
    'colorValue': colorValue,
    if (month != null) 'month': month,
  };
}

class BillsRepo {
  const BillsRepo();

  static const _users = UsersRepo();
  static const _activity = ActivityRepo();
  static const _notify = NotificationsRepo();

  CollectionReference<Map<String, dynamic>> _col(String uid, bool credit) =>
      credit ? Refs.ownedCol(uid) : Refs.debitCol(uid);

  Stream<List<BillItem>> watch(String userId, {bool credit = false}) {
    return _col(userId, credit).snapshots().map((s) {
      final list = s.docs
          .map((d) => BillItem.fromMap(d.data(), d.id, userId))
          .toList();
      list.sort((a, b) => b.sortDate.compareTo(a.sortDate));
      return list;
    });
  }

  Future<List<BillItem>> fetch(String userId, {bool credit = false}) async {
    final s = await _col(userId, credit).get();
    return s.docs.map((d) => BillItem.fromMap(d.data(), d.id, userId)).toList();
  }

  /// Adds the same (or per-user) line to several residents at once.
  Future<void> addToMany({
    required AppUser actor,
    required String? apartmentId,
    required Map<String, double> amounts, // userId -> amount
    required BillDraft draft,
    bool credit = false,
    bool notify = true,
  }) async {
    final batch = Refs.db.batch();
    amounts.forEach((uid, amount) {
      final ref = _col(uid, credit).doc();
      batch.set(ref, {
        ...draft.toMap(),
        'recordMoneyValue': amount,
        'status': ItemStatus.pending,
        'paymentState': PaymentState.none,
        'paidAmount': 0.0,
        'apartmentId': apartmentId,
        'createdById': actor.id,
        'createdByName': actor.displayName,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
    await batch.commit();
    await Future.wait(amounts.keys.map(_users.recalcTotals));
    await _activity.log(
      apartmentId,
      actor,
      credit ? 'credit_added' : 'bill_added',
      '${draft.recordName} × ${amounts.length}',
    );
    if (notify) {
      for (final e in amounts.entries) {
        await _notify.send(
          userIds: [e.key],
          title: credit ? 'مستحق جديد لك' : 'بند جديد في فاتورتك',
          body: '${draft.recordName}: ${Money.format(e.value)}',
          type: 'bill',
          apartmentId: apartmentId,
          from: actor,
        );
      }
    }
  }

  Future<void> update({
    required AppUser actor,
    required BillItem item,
    required Map<String, dynamic> fields,
    bool credit = false,
  }) async {
    await _col(item.userId, credit).doc(item.id).update({
      ...fields,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedByName': actor.displayName,
    });
    await _users.recalcTotals(item.userId);
    await _activity.log(
      item.apartmentId,
      actor,
      'bill_edited',
      item.recordName,
    );
  }

  Future<void> delete({
    required AppUser actor,
    required BillItem item,
    bool credit = false,
  }) async {
    await _col(item.userId, credit).doc(item.id).delete();
    await _users.recalcTotals(item.userId);
    await _activity.log(
      item.apartmentId,
      actor,
      'bill_deleted',
      '${item.recordName} ${Money.format(item.recordMoneyValue)}',
    );
  }

  Future<void> setColor(BillItem item, int? color, {bool credit = false}) =>
      _col(item.userId, credit).doc(item.id).update({'colorValue': color});

  /// Manager records a payment (full or partial) on one line. It goes through
  /// a numbered receipt, so every payment has a "سند قبض".
  Future<String> recordPayment({
    required AppUser actor,
    required BillItem item,
    required double amount,
    required String method,
    String? apartmentIdForLedger,
    bool addIncome = true,
    String residentName = '',
    String reference = '',
    String? attachmentId,
  }) {
    return const ReceiptsRepo().collect(
      actor: actor,
      apartmentId: apartmentIdForLedger ?? item.apartmentId ?? Refs.legacyApartmentId,
      residentId: item.userId,
      residentName: residentName,
      amount: amount,
      method: method,
      itemIds: [item.id],
      reference: reference,
      attachmentId: attachmentId,
      addIncome: addIncome && apartmentIdForLedger != null,
    );
  }

  /// Undo "paid" back to pending.
  Future<void> reopen(AppUser actor, BillItem item) async {
    await Refs.debitCol(item.userId).doc(item.id).update({
      'status': ItemStatus.pending,
      'paidAmount': 0.0,
      'paymentState': PaymentState.none,
      'paidAt': null,
    });
    await _users.recalcTotals(item.userId);
    await _activity.log(item.apartmentId, actor, 'bill_reopened', item.recordName);
  }

  /// Resident says "I paid" → claim waiting for the manager.
  Future<void> claimPayment({
    required AppUser resident,
    required String apartmentId,
    required BillItem? item, // null = "pay everything I owe"
    required double amount,
    required String method,
    String reference = '',
    String? attachmentId,
    String? managerId,
    String allLabel = 'كل المطلوب',
  }) async {
    final claim = Refs.claimsCol(apartmentId).doc();
    final batch = Refs.db.batch();
    batch.set(claim, {
      'userId': resident.id,
      'userName': resident.displayName,
      'itemId': item?.id ?? PaymentClaim.allItems,
      'itemName': item?.recordName ?? allLabel,
      'amount': amount,
      'method': method,
      'reference': reference.trim(),
      'status': 'pending',
      'attachmentId': attachmentId,
      'createdAt': FieldValue.serverTimestamp(),
    });
    if (item != null) {
      batch.update(Refs.debitCol(resident.id).doc(item.id), {
        'paymentState': PaymentState.claimed,
        'paymentMethod': method,
        'lastClaimId': claim.id,
      });
    }
    await batch.commit();
    await _activity.log(
      apartmentId,
      resident,
      'payment_claimed',
      '${item?.recordName ?? allLabel} ${Money.format(amount)} ($method)',
    );
    if (managerId != null) {
      await _notify.send(
        userIds: [managerId],
        title: 'دفعة محتاجة تأكيد',
        body: '${resident.displayName}: ${item?.recordName ?? allLabel} ${Money.format(amount)}',
        type: 'payment',
        apartmentId: apartmentId,
        from: resident,
      );
    }
  }

  Stream<List<PaymentClaim>> watchClaims(String apartmentId, {bool pendingOnly = true}) {
    Query<Map<String, dynamic>> q = Refs.claimsCol(apartmentId);
    if (pendingOnly) q = q.where('status', isEqualTo: 'pending');
    return q.snapshots().map((s) {
      final list =
          s.docs.map((d) => PaymentClaim.fromMap(d.data(), d.id)).toList();
      list.sort((a, b) => (b.createdAt ?? DateTime(2100))
          .compareTo(a.createdAt ?? DateTime(2100)));
      return list;
    });
  }

  Future<void> reviewClaim({
    required AppUser actor,
    required String apartmentId,
    required PaymentClaim claim,
    required bool approve,
    bool addIncome = true,
    String note = '',
  }) async {
    await Refs.claimsCol(apartmentId).doc(claim.id).update({
      'status': approve ? 'approved' : 'rejected',
      'reviewNote': note,
      'reviewedByName': actor.displayName,
      'reviewedAt': FieldValue.serverTimestamp(),
    });
    if (claim.itemId == PaymentClaim.allItems) {
      if (approve) {
        await const ReceiptsRepo().collect(
          actor: actor,
          apartmentId: apartmentId,
          residentId: claim.userId,
          residentName: claim.userName,
          amount: claim.amount,
          method: claim.method,
          reference: claim.reference,
          attachmentId: claim.attachmentId,
          addIncome: addIncome,
        );
      } else {
        await _notify.send(
          userIds: [claim.userId],
          title: 'الدفعة ما اتأكدتش',
          body: note.isEmpty ? claim.itemName : '${claim.itemName}: $note',
          type: 'payment',
          apartmentId: apartmentId,
          from: actor,
        );
      }
      return;
    }
    final snap = await Refs.debitCol(claim.userId).doc(claim.itemId).get();
    final data = snap.data();
    if (data == null) return;
    final item = BillItem.fromMap(data, snap.id, claim.userId);
    if (approve) {
      await recordPayment(
        actor: actor,
        item: item,
        amount: claim.amount,
        method: claim.method,
        apartmentIdForLedger: apartmentId,
        addIncome: addIncome,
        residentName: claim.userName,
      );
    } else {
      await Refs.debitCol(claim.userId).doc(claim.itemId).update({
        'paymentState': PaymentState.rejected,
      });
      await _notify.send(
        userIds: [claim.userId],
        title: 'الدفعة ما اتأكدتش',
        body: note.isEmpty ? claim.itemName : '${claim.itemName}: $note',
        type: 'payment',
        apartmentId: apartmentId,
        from: actor,
      );
    }
  }
}
