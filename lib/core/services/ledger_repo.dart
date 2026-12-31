import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';
import '../models/app_user.dart';
import '../models/records.dart';
import 'activity_repo.dart';

class LedgerTotals {
  final double income;
  final double expense;
  const LedgerTotals(this.income, this.expense);
  double get balance => income - expense;

  static LedgerTotals of(Iterable<LedgerEntry> list) {
    double i = 0, e = 0;
    for (final x in list) {
      if (x.isIncome) {
        i += x.amount;
      } else {
        e += x.amount;
      }
    }
    return LedgerTotals(i, e);
  }
}

/// Apartment income / expense book.
class LedgerRepo {
  const LedgerRepo();
  static const _activity = ActivityRepo();

  Stream<List<LedgerEntry>> watch(String apartmentId) {
    return Refs.ledgerCol(apartmentId).snapshots().map((s) {
      final list =
          s.docs.map((d) => LedgerEntry.fromMap(d.data(), d.id)).toList();
      list.sort((a, b) => b.date.compareTo(a.date));
      return list;
    });
  }

  Future<String> add(
    String apartmentId,
    AppUser actor,
    Map<String, dynamic> data,
  ) async {
    final ref = await Refs.ledgerCol(apartmentId).add({
      ...data,
      'createdById': actor.id,
      'createdByName': actor.displayName,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await _activity.log(
      apartmentId,
      actor,
      data['type'] == 'income' ? 'income_added' : 'expense_added',
      '${data['title']} ${data['amount']}',
    );
    return ref.id;
  }

  Future<void> update(
    String apartmentId,
    AppUser actor,
    String id,
    Map<String, dynamic> data,
  ) async {
    await Refs.ledgerCol(apartmentId).doc(id).update({
      ...data,
      'updatedByName': actor.displayName,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await _activity.log(apartmentId, actor, 'ledger_edited', '${data['title']}');
  }

  /// Saves who-sees-what for one year (merged into apartments/{id}.ledgerYears).
  Future<void> setYear(String apartmentId, AppUser actor, int year, Map<String, dynamic> data) async {
    await Refs.apartment(apartmentId).set({
      'ledgerYears': {'$year': data},
    }, SetOptions(merge: true));
    await _activity.log(apartmentId, actor, 'ledger_year_settings', '$year');
  }

  /// Closes a year: totals are frozen and entries of that year can no longer change.
  Future<void> closeYear(String apartmentId, AppUser actor, int year, LedgerTotals totals) async {
    await Refs.apartment(apartmentId).set({
      'ledgerYears': {
        '$year': {
          'closed': true,
          'closedAt': FieldValue.serverTimestamp(),
          'closedById': actor.id,
          'closedByName': actor.displayName,
          'closedIncome': totals.income,
          'closedExpense': totals.expense,
        },
      },
    }, SetOptions(merge: true));
    await _activity.log(apartmentId, actor, 'ledger_year_closed', '$year');
  }

  Future<void> reopenYear(String apartmentId, AppUser actor, int year) async {
    await Refs.apartment(apartmentId).set({
      'ledgerYears': {
        '$year': {'closed': false, 'reopenedAt': FieldValue.serverTimestamp(), 'reopenedByName': actor.displayName},
      },
    }, SetOptions(merge: true));
    await _activity.log(apartmentId, actor, 'ledger_year_reopened', '$year');
  }

  Future<void> delete(String apartmentId, AppUser actor, LedgerEntry e) async {
    await Refs.ledgerCol(apartmentId).doc(e.id).delete();
    await _activity.log(apartmentId, actor, 'ledger_deleted', '${e.title} ${e.amount}');
  }
}
