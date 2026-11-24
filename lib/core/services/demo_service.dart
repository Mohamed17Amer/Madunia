import 'dart:developer';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../firebase/refs.dart';
import '../models/apartment.dart';
import '../models/app_user.dart';
import '../models/bill_item.dart';
import '../models/inquiry.dart';
import '../models/recurring_template.dart';
import '../utils/dates.dart';
import '../utils/usernames.dart';
import 'auth_service.dart';
import 'bills_repo.dart';
import 'inquiries_repo.dart';
import 'ledger_repo.dart';
import 'maintenance_repo.dart';
import 'receipts_repo.dart';
import 'recurring_service.dart';
import 'users_repo.dart';

/// Guest trial: every guest gets a private sandbox apartment filled with
/// sample data, and becomes its manager. Real apartments are never touched.
/// Sandboxes are flagged `isDemo: true` and removed after [lifetime].
class DemoService {
  const DemoService();
  static const lifetime = Duration(hours: 24);
  static const _users = UsersRepo();
  static final _prefs = SharedPreferencesAsync();
  static const _kApt = 'demo_apt_id';
  static const _kUser = 'demo_user_id';

  /// The guest's manager account: the same sandbox again if it is still alive
  /// on this device, otherwise a new one.
  Future<AppUser> startOrResume() async {
    await const AuthService().ensureSession();
    final aptId = await _prefs.getString(_kApt);
    final userId = await _prefs.getString(_kUser);
    if (aptId != null && userId != null) {
      final apt = await Refs.apartment(aptId).get();
      final created = F.date(apt.data()?['demoCreatedAt']);
      final u = await _users.byId(userId);
      if (apt.exists && u != null && created != null &&
          DateTime.now().difference(created) < lifetime) {
        return u;
      }
    }
    // Best effort: remove expired sandboxes before making a new one.
    try {
      await cleanup();
    } catch (e) {
      log('demo cleanup: $e');
    }
    final me = await _seed();
    await _prefs.setString(_kApt, me.apartmentId!);
    await _prefs.setString(_kUser, me.id);
    return me;
  }

  Future<AppUser> _person(String apt, String name, UserRole role, {String room = '', String phone = ''}) async {
    final first = name.split(' ').first;
    final id = await _users.create(
      username: Usernames.make(first == 'أنت' ? 'guest' : first, Usernames.suffix(4)),
      fullName: name,
      role: role,
      apartmentId: apt,
      roomLabel: room,
      phoneNumber: phone,
    );
    await _users.update(id, {'isDemo': true});
    return (await _users.byId(id))!;
  }

  Future<AppUser> _seed() async {
    final now = DateTime.now();
    final aptRef = await Refs.apartmentsCol().add({
      'name': 'شقة تجريبية',
      'floor': 'الدور التالت',
      'address': 'عنوان تجريبي',
      'dueDay': 5,
      'rules': Apartment.defaultRules,
      'shareLedgerWithResidents': true,
      'residentsSeeEachOther': false,
      'autoIncomeOnConfirm': true,
      'payment': const PaymentInfo(
        instapayHandle: 'demo@instapay',
        walletNumber: '01000000000',
        walletName: 'فودافون كاش',
        cashNote: 'الكاش بيتسلّم للمدير يوم 5',
      ).toMap(),
      'isDemo': true,
      'demoCreatedAt': Timestamp.fromDate(now),
      'createdAt': FieldValue.serverTimestamp(),
    });
    final apt = aptRef.id;

    final me = await _person(apt, 'أنت (مدير تجريبي)', UserRole.manager, room: 'الأوضة 1');
    await aptRef.update({'managerId': me.id});
    final ahmed = await _person(apt, 'أحمد محمود', UserRole.resident, room: 'الأوضة 2', phone: '01000000001');
    final kareem = await _person(apt, 'كريم علي', UserRole.resident, room: 'الأوضة 3', phone: '01000000002');
    final omar = await _person(apt, 'عمر حسن', UserRole.resident, room: 'الأوضة الكبيرة', phone: '01000000003');
    final all = [me, ahmed, kareem, omar];

    const bills = BillsRepo();
    await bills.addToMany(
      actor: me,
      apartmentId: apt,
      amounts: {for (final u in all) u.id: u.id == omar.id ? 1800 : 1500},
      draft: BillDraft(
        recordName: 'إيجار الشهر',
        amount: 1500,
        category: BillCategory.rent,
        dueDate: DateTime(now.year, now.month, 5),
        colorValue: 0xFF2E7D6B,
      ),
      notify: false,
    );
    await bills.addToMany(
      actor: me,
      apartmentId: apt,
      amounts: {for (final u in all) u.id: 120},
      draft: const BillDraft(recordName: 'فاتورة الكهربا', amount: 480, category: BillCategory.electricity, colorValue: 0xFFD28A1E),
      notify: false,
    );
    await bills.addToMany(
      actor: me,
      apartmentId: apt,
      amounts: {for (final u in all) u.id: 75},
      draft: const BillDraft(recordName: 'باقة النت', amount: 300, category: BillCategory.internet, colorValue: 0xFF3B6FB6),
      notify: false,
    );

    await const RecurringService().save(
      actor: me,
      apartmentId: apt,
      recordName: 'إيجار',
      amount: 1500,
      category: BillCategory.rent,
      dayOfMonth: 1,
      splitMode: SplitMode.each,
      applyToAll: true,
      specificUserIds: const [],
      perUserAmounts: {omar.id: 1800},
      colorValue: 0xFF2E7D6B,
    );
    // This month's rent is already added above: don't post it again today.
    final tpls = await Refs.templatesCol().where('apartmentId', isEqualTo: apt).get();
    for (final t in tpls.docs) {
      await t.reference.update({'lastRunMonth': Dates.ym(now)});
    }

    // Ahmed paid everything, Kareem paid part of the rent.
    const receipts = ReceiptsRepo();
    await receipts.collect(
      actor: me, apartmentId: apt, residentId: ahmed.id, residentName: ahmed.displayName,
      amount: 1695, method: 'instapay', reference: '123456789',
    );
    await receipts.collect(
      actor: me, apartmentId: apt, residentId: kareem.id, residentName: kareem.displayName,
      amount: 800, method: 'cash',
    );

    await const LedgerRepo().add(apt, me, {
      'type': 'expense',
      'title': 'إيجار صاحب الشقة',
      'amount': 4500,
      'category': 'rent',
      'date': Timestamp.fromDate(now),
    });
    await const LedgerRepo().add(apt, me, {
      'type': 'expense',
      'title': 'سباك - تصليح الحوض',
      'amount': 250,
      'category': 'maintenance',
      'date': Timestamp.fromDate(now),
    });

    await const MaintenanceRepo().create(
      apartmentId: apt,
      actor: kareem,
      title: 'السخان مش بيسخّن',
      description: 'من امبارح المية ساقعة في الحمام.',
      place: 'الحمام',
      priority: 'urgent',
    );
    await const InquiriesRepo().create(
      apartmentId: apt,
      by: omar,
      topic: InquiryTopic.bill,
      subject: 'ليه إيجاري 1800؟',
      text: 'كنت عايز أفهم الفرق في الإيجار عن باقي الأوض.',
      managerId: me.id,
    );
    return (await _users.byId(me.id))!;
  }

  /// Removes sandboxes older than [lifetime] (all of them with [everything]).
  /// Returns how many were removed.
  Future<int> cleanup({bool everything = false, int max = 5}) async {
    final s = await Refs.apartmentsCol().where('isDemo', isEqualTo: true).get();
    var n = 0;
    for (final d in s.docs) {
      if (n >= max && !everything) break;
      final created = F.date(d.data()['demoCreatedAt']);
      final old = created == null || DateTime.now().difference(created) > lifetime;
      if (!everything && !old) continue;
      await _deleteSandbox(d.id);
      n++;
    }
    return n;
  }

  Future<void> _deleteSandbox(String aptId) async {
    final users = await Refs.usersCol().where('apartmentId', isEqualTo: aptId).get();
    for (final u in users.docs) {
      if (u.data()['isDemo'] == true) await _users.deleteHard(u.id);
    }
    for (final sub in const ['ledger', 'maintenance', 'paymentClaims', 'activity', 'inquiries', 'receipts']) {
      final docs = await Refs.apartment(aptId).collection(sub).get();
      for (var i = 0; i < docs.docs.length; i += 400) {
        final b = Refs.db.batch();
        for (final x in docs.docs.skip(i).take(400)) {
          b.delete(x.reference);
        }
        await b.commit();
      }
    }
    final tpl = await Refs.templatesCol().where('apartmentId', isEqualTo: aptId).get();
    final notes = await Refs.notificationsCol().where('apartmentId', isEqualTo: aptId).get();
    final b = Refs.db.batch();
    for (final x in [...tpl.docs, ...notes.docs]) {
      b.delete(x.reference);
    }
    b.delete(Refs.apartment(aptId));
    await b.commit();
  }

  /// Leaves the trial on this device (the sandbox stays until it expires).
  Future<void> forget() async {
    await _prefs.remove(_kApt);
    await _prefs.remove(_kUser);
  }
}
