import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/app_user.dart';
import '../../core/models/bill_item.dart';
import '../../core/router/nav.dart';
import '../../core/services/bills_repo.dart';
import '../../core/services/chat_repo.dart';
import '../../core/services/ledger_repo.dart';
import '../../core/services/maintenance_repo.dart';
import '../../core/services/places_repo.dart';
import '../../core/services/receipts_repo.dart';
import '../../core/services/users_repo.dart';
import '../../core/session/perms.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/arabic.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/ui.dart';
import '../chat/chat_pages.dart';

class _Hit {
  final String kind; // page | person | apartment | bill | ledger | maintenance | receipt | chat
  final IconData icon;
  final String title;
  final String subtitle;
  final String haystack;
  final String route;
  final DateTime? date;
  const _Hit(this.kind, this.icon, this.title, this.subtitle, this.haystack, this.route, {this.date});
}

/// Pages anyone can jump to from the search / assistant.
List<(String key, IconData icon, String route, List<String> words)> appPages(AppUser me) {
  final apt = me.apartmentId;
  return [
    ('my_bill', Icons.receipt_long_rounded, apt == null ? '/' : '/apt/$apt/resident/${me.id}', ['فاتورة', 'فواتير', 'حسابي', 'bill']),
    ('chats', Icons.forum_rounded, '/chats', ['شات', 'رسائل', 'محادثة', 'chat']),
    ('notifications', Icons.notifications_rounded, '/notifications', ['اشعار', 'إشعارات', 'تنبيه']),
    ('my_profile', Icons.badge_rounded, '/profile', ['بروفايل', 'ملفي', 'بياناتي', 'profile']),
    ('security', Icons.lock_rounded, '/security', ['امان', 'رقم سري', 'pin', 'وجه', 'بصمة']),
    ('id_title', Icons.credit_card_rounded, '/id-card', ['بطاقة', 'رقم قومي', 'هوية']),
    ('guide', Icons.menu_book_rounded, '/guide', ['دليل', 'شرح', 'مساعدة', 'help']),
    ('calculator', Icons.calculate_rounded, '/calculator', ['حاسبة', 'احسب', 'calculator']),
    ('assistant', Icons.smart_toy_rounded, '/assistant', ['مساعد', 'بوت', 'bot']),
    ('dev_team', Icons.groups_rounded, '/developers', ['فريق', 'مطور', 'تطوير']),
    ('reminders', Icons.mosque_rounded, '/reminders', ['صلاه', 'اذان', 'اذكار', 'ذكر', 'prayer']),
    ('alarms', Icons.alarm_rounded, '/alarms', ['منبه', 'منبهات', 'alarm']),
    ('todo_title', Icons.checklist_rounded, '/todo', ['مهام', 'مهمه', 'todo', 'to do']),
    ('my_location', Icons.sos_rounded, '/location', ['نجده', 'موقعي', 'لوكيشن', 'sos', 'location']),
    if (me.isManager) ('people_locations', Icons.share_location_rounded, '/locations', ['مواقع', 'لوكيشن السكان']),
    if (apt != null) ...[
      ('maintenance', Icons.build_rounded, '/apt/$apt/maintenance', ['صيانة', 'عطل', 'تصليح']),
      ('ledger', Icons.account_balance_rounded, '/apt/$apt/ledger', ['ايرادات', 'مصروفات', 'خزنة', 'ledger']),
      ('receipts', Icons.receipt_rounded, '/apt/$apt/receipts', ['سند', 'سندات', 'قبض', 'ايصال']),
      ('rules', Icons.rule_rounded, '/apt/$apt/rules', ['قواعد', 'قوانين', 'شروط']),
      ('inquiries', Icons.help_center_rounded, '/apt/$apt/inquiries', ['استفسار', 'سؤال']),
      if (me.isManager) ...[
        ('residents', Icons.group_rounded, '/apt/$apt/residents', ['سكان', 'ساكن', 'residents']),
        ('deposits', Icons.savings_rounded, '/apt/$apt/deposits', ['تأمين', 'تامين', 'deposit']),
        ('import_title', Icons.upload_file_rounded, '/apt/$apt/import', ['استيراد', 'اكسل', 'excel', 'csv', 'pdf']),
        ('id_review', Icons.verified_user_rounded, '/apt/$apt/ids', ['بطاقات', 'تأكيد']),
        ('apt_settings', Icons.settings_rounded, '/apt/$apt/settings', ['اعدادات', 'إعدادات الشقة']),
      ],
    ],
    if (me.isBuildingOwner) ('buildings', Icons.apartment_rounded, '/buildings', ['عمارات', 'عمارة', 'كمبوند']),
  ];
}

/// One search box for everything: people, bills, income / expenses,
/// maintenance, receipts, chats and pages.
class SearchPage extends StatefulWidget {
  final String initial;
  const SearchPage({super.key, this.initial = ''});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  late final _ctrl = TextEditingController(text: widget.initial);
  Future<List<_Hit>>? _index;
  String _kind = 'all';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _index ??= _build(context.read<SessionCubit>().state.user!);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  static Future<List<T>> _safe<T>(Future<List<T>> f) async {
    try {
      return await f;
    } catch (_) {
      return <T>[];
    }
  }

  Future<List<_Hit>> _build(AppUser me) async {
    final hits = <_Hit>[];
    final tr = context.t;
    String roleL(UserRole r) => Labels.role(context, r);
    String catL(BillCategory c) => Labels.category(context, c);
    for (final p in appPages(me)) {
      hits.add(_Hit('page', p.$2, tr(p.$1), tr('search_page'), '${tr(p.$1)} ${p.$4.join(' ')}', p.$3));
    }
    final apts = await _safe(const PlacesRepo().watchApartments().first);
    final users = await _safe(const UsersRepo().watchAll().first);
    final myApt = apts.where((a) => a.id == me.apartmentId).firstOrNull;
    final manage = myApt != null && Perms.canManageApartment(me, myApt);

    for (final u in chatContacts(me, users, apts)) {
      final route = (manage && u.apartmentId == myApt.id) || me.isPlatformOwner
          ? (u.apartmentId == null ? '/account/${u.id}' : '/apt/${u.apartmentId}/resident/${u.id}')
          : 'dm:${u.id}';
      // usernames are a login key: only managers see / search them
      hits.add(_Hit('person', Icons.person_rounded, u.displayName, '${roleL(u.role)}${u.roomLabel.isEmpty ? '' : ' · ${u.roomLabel}'}',
          '${u.displayName} ${me.isManager ? u.uniqueName : ''} ${u.phoneNumber} ${u.roomLabel} ${u.job} ${u.roleTitle}', route));
    }
    if (me.isBuildingOwner) {
      for (final a in apts.where((a) => !a.isDemo && (me.isPlatformOwner || (a.buildingId != null && me.buildingIds.contains(a.buildingId))))) {
        hits.add(_Hit('apartment', Icons.home_work_rounded, a.name, a.address, '${a.name} ${a.address} ${a.floor}', '/apt/${a.id}'));
      }
    }
    if (myApt != null) {
      final aptId = myApt.id;
      final people = manage ? users.where((u) => u.apartmentId == aptId).toList() : [me];
      for (final u in people) {
        final items = await _safe(const BillsRepo().fetch(u.id));
        for (final i in items) {
          hits.add(_Hit(
            'bill',
            Labels.categoryIcon(i.category),
            '${i.recordName} — ${Money.format(i.recordMoneyValue)}',
            '${u.displayName} · ${catL(i.category)} · ${tr(i.isPaid ? 'f_paid' : 'f_due')}${i.dueDate == null ? '' : ' · ${Dates.day(i.dueDate)}'}',
            '${i.recordName} ${i.note} ${i.recordMoneyValue} ${u.displayName} ${catL(i.category)} ${i.month ?? ''}',
            '/apt/$aptId/resident/${u.id}',
            date: i.sortDate,
          ));
        }
      }
      if (Perms.canSeeLedger(me, myApt)) {
        final ledger = await _safe(const LedgerRepo().watch(aptId).first);
        for (final e in ledger) {
          hits.add(_Hit('ledger', e.isIncome ? Icons.south_west_rounded : Icons.north_east_rounded, '${e.title} — ${Money.format(e.amount)}',
              '${tr(e.isIncome ? 'income' : 'expense')} · ${Dates.day(e.date)}', '${e.title} ${e.note} ${e.amount} ${e.category}', '/apt/$aptId/ledger', date: e.date));
        }
      }
      final maint = await _safe(const MaintenanceRepo().watch(aptId).first);
      for (final m in maint) {
        hits.add(_Hit('maintenance', Icons.build_rounded, m.title, '${m.createdByName} · ${m.status}', '${m.title} ${m.description} ${m.place} ${m.createdByName}',
            '/apt/$aptId/maintenance/${m.id}', date: m.createdAt));
      }
      final rec = await _safe(const ReceiptsRepo().watch(aptId, userId: manage ? null : me.id).first);
      for (final r in rec) {
        hits.add(_Hit('receipt', Icons.receipt_rounded, '${tr('receipt_voucher')} #${r.number} — ${Money.format(r.amount)}', '${r.userName} · ${Dates.day(r.createdAt)}',
            '${r.number} ${r.userName} ${r.amount} ${r.reference} ${r.note}', '/apt/$aptId/receipt/${r.id}', date: r.createdAt));
      }
    }
    final chats = await _safe(const ChatRepo().watchMine(me.id).first);
    for (final c in chats) {
      hits.add(_Hit('chat', Icons.forum_rounded, c.titleFor(me.id), c.lastText, '${c.titleFor(me.id)} ${c.lastText}', '/chat/${c.id}', date: c.lastAt));
    }
    return hits;
  }

  Future<void> _open(_Hit h) async {
    if (h.route.startsWith('dm:')) {
      final me = context.read<SessionCubit>().state.user!;
      final router = GoRouter.of(context);
      final other = await const UsersRepo().byId(h.route.substring(3));
      if (other == null) return;
      final id = await const ChatRepo().openDirect(me, other);
      router.open('/chat/$id');
      return;
    }
    context.swap(h.route);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: TextField(
        controller: _ctrl,
        autofocus: true,
        decoration: InputDecoration(hintText: context.t('search_all_hint'), border: InputBorder.none, filled: false),
        onChanged: (_) => setState(() {}),
      ),
      actions: [
        if (_ctrl.text.isNotEmpty)
          IconButton(icon: const Icon(Icons.clear_rounded), onPressed: () => setState(_ctrl.clear)),
      ],
    ),
    body: FutureBuilder<List<_Hit>>(
      future: _index,
      builder: (context, s) {
        if (!s.hasData) return const LoadingView();
        final words = Arabic.normalize(_ctrl.text).split(' ').where((w) => w.isNotEmpty).toList();
        final all = s.data!;
        var list = words.isEmpty
            ? all.where((h) => h.kind == 'page').toList()
            : all.where((h) {
                final hay = Arabic.normalize(h.haystack);
                return words.every(hay.contains);
              }).toList();
        final kinds = {for (final h in list) h.kind};
        if (_kind != 'all') list = list.where((h) => h.kind == _kind).toList();
        list.sort((a, b) {
          if (a.kind == 'page' && b.kind != 'page') return -1;
          if (b.kind == 'page' && a.kind != 'page') return 1;
          return (b.date ?? DateTime(2000)).compareTo(a.date ?? DateTime(2000));
        });
        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 32),
          children: [
            Constrained(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (words.isNotEmpty)
                    SizedBox(
                      height: 44,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final k in ['all', ...kinds])
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: ChoiceChip(label: Text(context.t('sk_$k')), selected: _kind == k, onSelected: (_) => setState(() => _kind = k)),
                            ),
                        ],
                      ),
                    ),
                  if (words.isNotEmpty) Text(context.tf('results_n', {'n': list.length}), style: const TextStyle(fontSize: 12)),
                  if (words.isNotEmpty && list.isEmpty) EmptyState(icon: Icons.search_off_rounded, title: context.t('no_results')),
                  for (final h in list.take(150))
                    Card(
                      margin: const EdgeInsets.only(bottom: 4),
                      child: ListTile(
                        leading: Icon(h.icon),
                        title: Text(h.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: h.subtitle.isEmpty ? null : Text(h.subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
                        onTap: () => _open(h),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}
