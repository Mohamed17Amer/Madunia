import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';
import '../models/app_user.dart';
import '../models/deposit.dart';
import 'activity_repo.dart';

class DepositsRepo {
  const DepositsRepo();

  Stream<List<Deposit>> watch(String aptId) => Refs.depositsCol(aptId).snapshots().map((s) {
    final list = s.docs.map((d) => Deposit.fromMap(d.data(), d.id)).toList();
    list.sort((a, b) => (b.paidOn ?? b.createdAt ?? DateTime(2000)).compareTo(a.paidOn ?? a.createdAt ?? DateTime(2000)));
    return list;
  });

  Future<void> save(String aptId, AppUser actor, {String? id, required Map<String, dynamic> data}) async {
    if (id == null) {
      await Refs.depositsCol(aptId).add({
        ...data,
        'createdAt': FieldValue.serverTimestamp(),
        'createdByName': actor.displayName,
      });
      await const ActivityRepo().log(aptId, actor, 'deposit_added', '${data['userName']} ${data['amount']}');
    } else {
      await Refs.depositsCol(aptId).doc(id).set({...data, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
    }
  }

  /// Gives back [refund] and keeps [deduct]; closes it when nothing is left.
  Future<void> settle(String aptId, AppUser actor, Deposit d, {required double refund, required double deduct, String note = ''}) async {
    final refunded = d.refunded + refund;
    final deducted = d.deducted + deduct;
    final left = d.amount - refunded - deducted;
    await Refs.depositsCol(aptId).doc(d.id).set({
      'refunded': refunded,
      'deducted': deducted,
      if (note.trim().isNotEmpty) 'deductionNote': [d.deductionNote, note.trim()].where((s) => s.isNotEmpty).join(' | '),
      if (left <= 0.009) 'closedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await const ActivityRepo().log(aptId, actor, 'deposit_settled', '${d.userName} -$refund / $deduct');
  }

  Future<void> delete(String aptId, AppUser actor, Deposit d) async {
    await Refs.depositsCol(aptId).doc(d.id).delete();
    await const ActivityRepo().log(aptId, actor, 'deposit_deleted', d.userName);
  }
}
