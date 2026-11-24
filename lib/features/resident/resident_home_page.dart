import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/bill_item.dart';
import '../../core/services/bills_repo.dart';
import '../../core/session/perms.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/ui.dart';
import '../bills/bill_sheet.dart';
import '../bills/bill_tile.dart';
import '../bills/pay_sheet.dart';
import '../common/apt_loader.dart';
import '../notifications/inbox_cubit.dart';
import '../notifications/notifications_page.dart';

/// Resident home: what I owe, pay, quick links, latest notices.
class ResidentHomePage extends StatelessWidget {
  final String aptId;
  final VoidCallback? onOpenBill;
  const ResidentHomePage({super.key, required this.aptId, this.onOpenBill});

  @override
  Widget build(BuildContext context) => AptLoader(
    aptId: aptId,
    builder: (context, d) => _Home(data: d, onOpenBill: onOpenBill),
  );
}

class _Home extends StatefulWidget {
  final AptData data;
  final VoidCallback? onOpenBill;
  const _Home({required this.data, this.onOpenBill});

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  late final _items = const BillsRepo().watch(widget.data.me.id);

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final me = d.residentById(d.me.id) ?? d.me;
    final cs = Theme.of(context).colorScheme;
    final base = '/apt/${d.apt.id}';
    final hour = DateTime.now().hour;
    final greet = context.t(hour < 12 ? 'good_morning' : 'good_evening');

    return StreamBuilder<List<BillItem>>(
      stream: _items,
      builder: (context, snap) {
        final items = snap.data ?? const <BillItem>[];
        final due = items.where((i) => i.isOwed).toList()
          ..sort((a, b) => (a.dueDate ?? a.sortDate).compareTo(b.dueDate ?? b.sortDate));
        final clear = me.netDue <= 0.009;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Constrained(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('$greet، ${me.displayName.split(' ').first}',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  Text(d.apt.name, style: TextStyle(color: cs.onSurfaceVariant)),
                  const Gap(14),
                  Card(
                    color: clear ? const Color(0xFF2E7D6B) : cs.primary,
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.t(clear ? 'all_clear' : 'you_owe'),
                            style: TextStyle(color: cs.onPrimary, fontWeight: FontWeight.w600),
                          ),
                          const Gap(6),
                          MoneyText(
                            clear ? 0 : me.netDue,
                            style: Theme.of(context).textTheme.displaySmall?.copyWith(color: cs.onPrimary),
                          ),
                          if (me.totalOwnedMoney > 0)
                            Text(
                              '${context.t('credits')}: ${Money.format(me.totalOwnedMoney)}',
                              style: TextStyle(color: cs.onPrimary.withValues(alpha: 0.8)),
                            ),
                          const Gap(14),
                          Row(
                            children: [
                              if (due.isNotEmpty && !due.first.isClaimed)
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: cs.onPrimary,
                                    foregroundColor: cs.primary,
                                  ),
                                  icon: const Icon(Icons.payments_rounded),
                                  label: Text(context.t('pay_now')),
                                  onPressed: () => showPaySheet(context, item: due.first, me: d.me, apt: d.apt),
                                ),
                              const Gap(8),
                              TextButton(
                                style: TextButton.styleFrom(foregroundColor: cs.onPrimary),
                                onPressed: widget.onOpenBill,
                                child: Text(context.t('see_bill')),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Gap(12),
                  StatGrid(children: [
                    StatTile(
                      label: context.t('maintenance'),
                      value: context.t('request_short'),
                      icon: Icons.build_rounded,
                      color: const Color(0xFFC0563A),
                      onTap: () => context.push('$base/maintenance'),
                    ),
                    if (Perms.canSeeLedger(d.me, d.apt))
                      StatTile(
                        label: context.t('ledger'),
                        value: context.t('apt_money'),
                        icon: Icons.menu_book_rounded,
                        color: const Color(0xFF3B6FB6),
                        onTap: () => context.push('$base/ledger'),
                      ),
                    StatTile(
                      label: context.t('rules'),
                      value: context.t('rules_short'),
                      icon: Icons.rule_rounded,
                      color: const Color(0xFF8E4FB5),
                      onTap: () => context.push('$base/rules'),
                    ),
                    StatTile(
                      label: context.t('profile'),
                      value: '${(me.profileCompletion * 100).round()}%',
                      icon: Icons.badge_rounded,
                      color: const Color(0xFFD28A1E),
                      onTap: () => context.push('/profile'),
                    ),
                  ]),
                  if (due.isNotEmpty) ...[
                    SectionTitle(
                      context.t('due_now'),
                      trailing: TextButton(onPressed: widget.onOpenBill, child: Text(context.t('see_all'))),
                    ),
                    for (var i = 0; i < due.length && i < 4; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: BillTile(
                          item: due[i],
                          index: i,
                          onTap: () => showBillSheet(
                            context,
                            item: due[i],
                            me: d.me,
                            apt: d.apt,
                            canManage: d.canManage,
                          ),
                        ),
                      ),
                  ],
                  BlocBuilder<InboxCubit, InboxState>(
                    builder: (context, s) {
                      final news = s.items
                          .where((n) => n.type == 'announcement' || n.type == 'reminder')
                          .take(3)
                          .toList();
                      if (news.isEmpty) return const SizedBox.shrink();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SectionTitle(context.t('announcements')),
                          for (final n in news)
                            Card(
                              child: ListTile(
                                leading: Icon(NotificationsPage.iconFor(n.type), color: cs.primary),
                                title: Text(n.title),
                                subtitle: n.body.isEmpty ? null : Text(n.body),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
