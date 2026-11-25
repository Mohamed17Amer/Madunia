import 'dart:developer';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../firebase/refs.dart';
import '../models/app_user.dart';
import '../models/bill_item.dart';
import '../models/recurring_template.dart';
import '../utils/dates.dart';
import '../utils/money.dart';
import 'activity_repo.dart';
import 'notifications_repo.dart';
import 'users_repo.dart';

/// Fixed monthly lines (rent, internet, ...) stored in v1 `monthlyDebits`.
///
/// There is no server cron on the free Firebase plan, so the posting runs
/// when anyone of the apartment opens the app on/after the day of month.
/// It is idempotent: each posted line has the id `rec_<template>_<yyyyMM>`,
/// so running twice (or from two phones) never duplicates a line.
class RecurringService {
  const RecurringService();
  static const _users = UsersRepo();
  static const _activity = ActivityRepo();
  static const _notify = NotificationsRepo();

  Stream<List<RecurringTemplate>> watch(String apartmentId) {
    return Refs.templatesCol()
        .where('apartmentId', isEqualTo: apartmentId)
        .snapshots()
        .map((s) {
          final list = s.docs
              .map((d) => RecurringTemplate.fromMap(d.data(), d.id))
              .toList();
          list.sort((a, b) {
            if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
            return a.recordName.compareTo(b.recordName);
          });
          return list;
        });
  }

  Future<void> save({
    required AppUser actor,
    required String apartmentId,
    String? id,
    required String recordName,
    required double amount,
    required BillCategory category,
    required int dayOfMonth,
    required String splitMode,
    required bool applyToAll,
    required List<String> specificUserIds,
    required Map<String, double> perUserAmounts,
    int? colorValue,
    String note = '',
    bool isActive = true,
  }) async {
    final data = <String, dynamic>{
      // v1 fields
      'recordName': recordName.trim(),
      'recordMoneyValue': amount,
      'status': ItemStatus.pending,
      'isActive': isActive,
      'applyToAllUsers': applyToAll,
      'userGroups': <String>[],
      'specificUserIds': applyToAll ? <String>[] : specificUserIds,
      // v2 fields
      'apartmentId': apartmentId,
      'category': category.key,
      'dayOfMonth': dayOfMonth.clamp(1, 28),
      'splitMode': splitMode,
      'perUserAmounts': perUserAmounts,
      'colorValue': colorValue,
      'note': note.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (id == null) {
      await Refs.templatesCol().add({
        ...data,
        'createdAt': FieldValue.serverTimestamp(),
      });
      await _activity.log(apartmentId, actor, 'recurring_added', recordName);
    } else {
      await Refs.templatesCol().doc(id).update(data);
      await _activity.log(apartmentId, actor, 'recurring_edited', recordName);
    }
  }

  Future<void> setActive(AppUser actor, RecurringTemplate t, bool active) async {
    await Refs.templatesCol().doc(t.id).update({'isActive': active});
    await _activity.log(
      t.apartmentId,
      actor,
      active ? 'recurring_enabled' : 'recurring_disabled',
      t.recordName,
    );
  }

  Future<void> delete(AppUser actor, RecurringTemplate t) async {
    await Refs.templatesCol().doc(t.id).delete();
    await _activity.log(t.apartmentId, actor, 'recurring_deleted', t.recordName);
  }

  /// True when the old admin app already posted [templateId] for [ym].
  /// A failed check (e.g. offline) counts as "not posted".
  Future<bool> _postedByOldAdmin(String userId, String templateId, String ym) async {
    try {
      final q = await Refs.debitCol(userId)
          .where('additionalFields.templateId', isEqualTo: templateId)
          .get();
      return q.docs.any((d) => F.map(d.data()['additionalFields'])['monthYear'] == ym);
    } catch (e) {
      log('recurring: duplicate check failed: $e');
      return false;
    }
  }

  /// Posts every due template of [apartmentId] for the current month.
  /// Returns how many lines were created.
  Future<int> runDue({
    required String apartmentId,
    required AppUser actor,
    bool force = false,
    DateTime? now,
  }) async {
    final today = now ?? DateTime.now();
    final ym = Dates.ym(today);
    final tplSnap = await Refs.templatesCol()
        .where('apartmentId', isEqualTo: apartmentId)
        .get();
    final templates = tplSnap.docs
        .map((d) => RecurringTemplate.fromMap(d.data(), d.id))
        .where((t) => t.isActive)
        .where((t) => force || today.day >= t.dayOfMonth)
        .where((t) => t.lastRunMonth != ym)
        .toList();
    if (templates.isEmpty) return 0;

    final usersSnap = await Refs.usersCol()
        .where('apartmentId', isEqualTo: apartmentId)
        .get();
    final residents = usersSnap.docs
        .map((d) => AppUser.fromMap(d.data(), d.id))
        .where((u) => u.active && u.livesHere) // "manager only" doesn't pay
        .toList();

    var created = 0;
    final touched = <String>{};
    for (final t in templates) {
      final targets = t.applyToAllUsers
          ? residents
          : residents.where((u) => t.specificUserIds.contains(u.id)).toList();
      if (targets.isEmpty) continue;
      final due = DateTime(today.year, today.month, t.dayOfMonth);
      for (final u in targets) {
        final ref = Refs.debitCol(u.id).doc('rec_${t.id}_${ym.replaceAll('-', '')}');
        try {
          if ((await ref.get()).exists) continue;
          // The old admin app posts the same template with a random id and
          // the same additionalFields: don't post it twice in one month.
          if (await _postedByOldAdmin(u.id, t.id, ym)) continue;
          final amount = t.amountFor(u.id, targets.length);
          await ref.set({
            'recordName': '${t.recordName} - ${Dates.monthLabel(today)}',
            'recordMoneyValue': amount,
            'status': ItemStatus.pending,
            'paymentState': PaymentState.none,
            'paidAmount': 0.0,
            'category': t.category.key,
            'dueDate': Timestamp.fromDate(due),
            'colorValue': t.colorValue,
            'note': t.note,
            'apartmentId': apartmentId,
            'month': ym,
            'templateId': t.id,
            'createdById': actor.id,
            'createdByName': 'تلقائي',
            'createdAt': FieldValue.serverTimestamp(),
            // same keys v1 wrote, so madunia_admin keeps understanding them
            'additionalFields': {
              'isMonthlyDebit': true,
              'monthYear': ym,
              'templateId': t.id,
            },
          });
          created++;
          touched.add(u.id);
          await _notify.send(
            userIds: [u.id],
            title: 'بند الشهر نزل',
            body: '${t.recordName}: ${Money.format(amount)}',
            type: 'bill',
            apartmentId: apartmentId,
          );
        } catch (e) {
          log('recurring: ${t.id} -> ${u.id} failed: $e');
        }
      }
      await Refs.templatesCol().doc(t.id).update({'lastRunMonth': ym});
    }
    for (final uid in touched) {
      await _users.recalcTotals(uid);
    }
    if (created > 0) {
      await _activity.log(apartmentId, actor, 'recurring_posted', '$created ($ym)');
    }
    return created;
  }
}
