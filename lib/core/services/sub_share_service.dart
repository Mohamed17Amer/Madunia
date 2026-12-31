import 'dart:async';
import 'dart:developer';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../firebase/refs.dart';
import '../models/apartment.dart';
import '../models/app_user.dart';
import '../models/bill_item.dart';
import '../models/subscription.dart';
import '../utils/dates.dart';
import '../utils/money.dart';
import 'activity_repo.dart';
import 'bills_repo.dart';
import 'notifications_repo.dart';
import 'users_repo.dart';

/// The apartment's subscription split on its residents (v7.3):
/// on the 28th of each month every resident who shares the bills gets a line
/// "اشتراك مديونية" (plan price ÷ plan months ÷ people), except people the
/// manager left out. A resident who has not paid it 7 days after the 28th
/// gets the app in read-only (can still see and pay the bill, and chat with
/// the manager). Managers are never locked: they pay the platform owner.
class SubShareService {
  const SubShareService();
  static const dayOfMonth = 28;
  static const lockAfterDays = 7;
  static const kind = 'subscription';

  /// Monthly fee split into whole pounds; the extra pounds go to the first people
  /// (sorted by id) so the shares add up exactly to the fee.
  static Map<String, double> shares(double monthly, List<String> userIds) {
    if (userIds.isEmpty || monthly <= 0) return {};
    final ids = [...userIds]..sort();
    final whole = monthly.round();
    final base = whole ~/ ids.length;
    var extra = whole - base * ids.length;
    return {
      for (final id in ids) id: (base + (extra-- > 0 ? 1 : 0)).toDouble(),
    };
  }

  /// Posts this month's shares when due (idempotent: line id `sub_<yyyyMM>`).
  Future<int> runDue({required Apartment apt, required AppUser actor, DateTime? now}) async {
    final today = now ?? DateTime.now();
    final sub = apt.sub;
    if (sub.status(today) != SubStatus.active || sub.monthlyFee <= 0) return 0;
    if (today.day < dayOfMonth) return 0;
    final ym = Dates.ym(today);
    final lineId = 'sub_${ym.replaceAll('-', '')}';
    final users = (await Refs.usersCol().where('apartmentId', isEqualTo: apt.id).get())
        .docs
        .map((d) => AppUser.fromMap(d.data(), d.id))
        .where((u) => u.active && u.livesHere && !apt.subShareExcluded.contains(u.id))
        .toList();
    final split = shares(sub.monthlyFee, users.map((u) => u.id).toList());
    final due = DateTime(today.year, today.month, dayOfMonth);
    var created = 0;
    for (final u in users) {
      final ref = Refs.debitCol(u.id).doc(lineId);
      try {
        if ((await ref.get()).exists) continue;
        final amount = split[u.id] ?? 0;
        if (amount <= 0) continue;
        await ref.set({
          'recordName': 'اشتراك مديونية - ${Dates.monthLabel(today)}',
          'recordMoneyValue': amount,
          'status': ItemStatus.pending,
          'paymentState': PaymentState.none,
          'paidAmount': 0.0,
          'category': BillCategory.other.key,
          'dueDate': Timestamp.fromDate(due),
          'note': sub.planName,
          'apartmentId': apt.id,
          'month': ym,
          'kind': kind,
          'createdById': actor.id,
          'createdByName': 'تلقائي',
          'createdAt': FieldValue.serverTimestamp(),
          'additionalFields': {'isSubscription': true, 'monthYear': ym},
        });
        created++;
        await const UsersRepo().recalcTotals(u.id);
        await const NotificationsRepo().send(
          userIds: [u.id],
          title: 'اشتراك الشهر نزل',
          body: 'نصيبك من اشتراك مديونية: ${Money.format(amount)} — ادفعه قبل ${Dates.day(due.add(const Duration(days: lockAfterDays)))}',
          type: 'bill',
          apartmentId: apt.id,
        );
      } catch (e) {
        log('sub share -> ${u.id} failed: $e');
      }
    }
    if (created > 0) await const ActivityRepo().log(apt.id, actor, 'sub_share_posted', '$created ($ym)');
    return created;
  }

  /// Is this bill line an unpaid subscription share past its 7 days?
  static bool overdue(BillItem b, [DateTime? now]) {
    if (b.kind != kind || !b.isOwed) return false;
    final due = b.dueDate;
    if (due == null) return false;
    return (now ?? DateTime.now()).isAfter(due.add(const Duration(days: lockAfterDays)));
  }

  // ---------------------------------------------------------------- lock
  /// Current user's personal lock (null = not locked), kept live.
  static final lock = ValueNotifier<BillItem?>(null);
  static StreamSubscription<List<BillItem>>? _sub;
  static String? _watching;

  /// Starts / stops watching the signed-in user's own lines.
  static void watch(AppUser? me, Apartment? apt) {
    final key = me == null || apt == null ? null : '${me.id}/${apt.id}';
    if (key == _watching) return;
    _sub?.cancel();
    _sub = null;
    _watching = key;
    lock.value = null;
    if (me == null || apt == null) return;
    // Managers (and the platform owner) are never locked.
    if (me.isPlatformOwner || me.isManager || apt.managerId == me.id) return;
    _sub = const BillsRepo().watch(me.id).listen((items) {
      final late = items.where((b) => overdue(b)).toList()
        ..sort((a, b) => (a.dueDate ?? DateTime(2000)).compareTo(b.dueDate ?? DateTime(2000)));
      lock.value = late.isEmpty ? null : late.first;
    }, onError: (e) => log('sub lock watch: $e'));
  }

  static bool get locked => lock.value != null;
}
