import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/records.dart';
import '../../core/router/nav.dart';
import '../../core/services/bills_repo.dart';
import '../../core/services/ledger_repo.dart';
import '../../core/services/maintenance_repo.dart';
import '../../core/services/notifications_repo.dart';
import '../../core/services/recurring_service.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../common/apt_loader.dart';
import '../notifications/broadcast_sheet.dart';
import '../payments/receipts_pages.dart';

/// Apartment overview for the manager (and for owners drilling down).
class DashboardPage extends StatelessWidget {
  final String aptId;
  final bool embedded;
  const DashboardPage({super.key, required this.aptId, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    final body = AptLoader(
      aptId: aptId,
      requireManage: true,
      builder: (context, d) => _Dashboard(data: d),
    );
    if (embedded) return body;
    return Scaffold(appBar: AppBar(title: Text(context.t('apartment')), actions: const [ShotButton()]), body: body);
  }
}

class _Dashboard extends StatefulWidget {
  final AptData data;
  const _Dashboard({required this.data});

  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> {
  late final _ledger = const LedgerRepo().watch(widget.data.apt.id);
  late final _claims = const BillsRepo().watchClaims(widget.data.apt.id);
  late final _maint = const MaintenanceRepo().watch(widget.data.apt.id);
  bool _running = false;

  Future<void> _runRecurring() async {
    setState(() => _running = true);
    try {
      final n = await const RecurringService().runDue(
        apartmentId: widget.data.apt.id,
        actor: widget.data.me,
        force: true,
      );
      if (mounted) {
        showSnack(context, n == 0 ? context.t('recurring_nothing') : context.tf('recurring_done', {'n': n}));
      }
    } catch (_) {
      if (mounted) showSnack(context, context.t('err_generic'), error: true);
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _remindLate() async {
    final d = widget.data;
    final owing = d.residents.where((r) => r.netDue > 0.009).toList();
    if (owing.isEmpty) {
      showSnack(context, context.t('nobody_late'));
      return;
    }
    final title = context.t('reminder_title');
    final bodyTpl = context.t('reminder_body');
    final ok = await confirm(
      context,
      title: context.t('remind_all_q'),
      message: context.tf('remind_all_msg', {'n': owing.length}),
    );
    if (!ok) return;
    for (final r in owing) {
      await const NotificationsRepo().send(
        userIds: [r.id],
        title: title,
        body: bodyTpl.replaceAll('{amount}', Money.format(r.netDue)),
        type: 'reminder',
        apartmentId: d.apt.id,
        from: d.me,
      );
    }
    if (mounted) showSnack(context, context.t('sent'));
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final cs = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final base = '/apt/${d.apt.id}';

    return StreamBuilder<List<LedgerEntry>>(
      stream: _ledger,
      builder: (context, ls) {
        final ledger = ls.data ?? const <LedgerEntry>[];
        final month = LedgerTotals.of(ledger.where((e) => Dates.sameMonth(e.date, now)));
        final all = LedgerTotals.of(ledger);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Constrained(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Header(data: d),
                  const Gap(14),
                  StatGrid(children: [
                    StatTile(
                      label: context.t('total_due_residents'),
                      value: Money.format(d.totalOwed),
                      icon: Icons.account_balance_wallet_rounded,
                      color: cs.error,
                      onTap: () => context.open('$base/residents'),
                    ),
                    StatTile(
                      label: context.t('income_month'),
                      value: Money.format(month.income),
                      icon: Icons.trending_up_rounded,
                      color: const Color(0xFF2E7D6B),
                      onTap: () => context.open('$base/ledger'),
                    ),
                    StatTile(
                      label: context.t('expense_month'),
                      value: Money.format(month.expense),
                      icon: Icons.trending_down_rounded,
                      color: const Color(0xFFC0563A),
                      onTap: () => context.open('$base/ledger'),
                    ),
                    StatTile(
                      label: context.t('balance'),
                      value: Money.format(all.balance),
                      icon: Icons.savings_rounded,
                      color: const Color(0xFF3B6FB6),
                      onTap: () => context.open('$base/ledger'),
                    ),
                  ]),
                  const Gap(12),
                  StreamBuilder<List<PaymentClaim>>(
                    stream: _claims,
                    builder: (context, cs2) {
                      final n = cs2.data?.length ?? 0;
                      if (n == 0) return const SizedBox.shrink();
                      return Card(
                        color: const Color(0xFFD28A1E).withValues(alpha: 0.15),
                        child: ListTile(
                          leading: const Icon(Icons.hourglass_top_rounded, color: Color(0xFFD28A1E)),
                          title: Text(context.tf('claims_waiting', {'n': n})),
                          trailing: const Icon(Icons.chevron_left_rounded),
                          onTap: () => context.open('$base/payments'),
                        ),
                      );
                    },
                  ),
                  StreamBuilder<List<MaintenanceRequest>>(
                    stream: _maint,
                    builder: (context, ms) {
                      final open = (ms.data ?? const []).where((m) => !m.isClosed).length;
                      if (open == 0) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Card(
                          color: cs.errorContainer.withValues(alpha: 0.5),
                          child: ListTile(
                            leading: Icon(Icons.build_circle_rounded, color: cs.error),
                            title: Text(context.tf('maint_open_n', {'n': open})),
                            trailing: const Icon(Icons.chevron_left_rounded),
                            onTap: () => context.open('$base/maintenance'),
                          ),
                        ),
                      );
                    },
                  ),
                  SectionTitle(context.t('quick_actions')),
                  _Actions(children: [
                    _Action(Icons.post_add_rounded, context.t('add_bill'), () => context.open('$base/bill/new')),
                    _Action(Icons.call_split_rounded, context.t('split_bill'), () => context.open('$base/bill/new?split=1')),
                    _Action(Icons.event_repeat_rounded, context.t('recurring'), () => context.open('$base/recurring')),
                    _Action(Icons.group_rounded, context.t('residents'), () => context.open('$base/residents')),
                    _Action(Icons.add_card_rounded, context.t('collect'), () => showCollectSheet(context, d)),
                    _Action(Icons.receipt_rounded, context.t('receipts'), () => context.open('$base/receipts')),
                    _Action(Icons.verified_rounded, context.t('payments'), () => context.open('$base/payments')),
                    _Action(Icons.menu_book_rounded, context.t('ledger'), () => context.open('$base/ledger')),
                    _Action(Icons.build_rounded, context.t('maintenance'), () => context.open('$base/maintenance')),
                    _Action(Icons.forum_rounded, context.t('inquiries'), () => context.open('$base/inquiries')),
                    _Action(Icons.campaign_rounded, context.t('announce'), () => showBroadcastSheet(context, d)),
                    _Action(Icons.notification_important_rounded, context.t('remind_late'), _remindLate),
                    _Action(
                      _running ? Icons.hourglass_bottom_rounded : Icons.playlist_add_check_rounded,
                      context.t('run_recurring'),
                      _running ? null : _runRecurring,
                    ),
                    _Action(Icons.savings_rounded, context.t('deposits'), () => context.open('$base/deposits')),
                    _Action(Icons.verified_user_rounded, context.t('id_review'), () => context.open('$base/ids')),
                    _Action(Icons.upload_file_rounded, context.t('import_title'), () => context.open('$base/import')),
                    _Action(Icons.share_location_rounded, context.t('people_locations'), () => context.open('/locations')),
                    _Action(Icons.history_rounded, context.t('activity'), () => context.open('$base/activity')),
                    _Action(Icons.tune_rounded, context.t('apt_settings'), () => context.open('$base/settings')),
                  ]),
                  SectionTitle(
                    context.t('top_due'),
                    trailing: TextButton(
                      onPressed: () => context.open('$base/residents'),
                      child: Text(context.t('see_all')),
                    ),
                  ),
                  ..._topDue(context, d, base),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _topDue(BuildContext context, AptData d, String base) {
    final list = [...d.residents]..sort((a, b) => b.netDue.compareTo(a.netDue));
    final owing = list.where((r) => r.netDue > 0.009).take(5).toList();
    if (owing.isEmpty) {
      return [
        Card(
          child: ListTile(
            leading: const Icon(Icons.celebration_rounded, color: Color(0xFF2E7D6B)),
            title: Text(context.t('nobody_late')),
          ),
        ),
      ];
    }
    return [
      for (final r in owing)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Card(
            child: ListTile(
              leading: Avatar(text: r.initials, color: r.avatarColor, userId: r.id, photoRev: r.photoRev, size: 38),
              title: Text(r.displayName),
              subtitle: r.roomLabel.isEmpty ? null : Text(r.roomLabel),
              trailing: MoneyText(r.netDue, colored: true),
              onTap: () => context.open('$base/resident/${r.id}'),
            ),
          ),
        ),
    ];
  }
}

class _Header extends StatelessWidget {
  final AptData data;
  const _Header({required this.data});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      color: cs.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(Icons.home_work_rounded, size: 36, color: cs.onPrimaryContainer),
            const Gap(12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    data.apt.name,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                  Text(
                    context.tf('apt_sub', {
                      'n': data.residents.length,
                      'day': data.apt.dueDay,
                    }),
                    style: TextStyle(color: cs.onPrimaryContainer.withValues(alpha: 0.8)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Action {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const _Action(this.icon, this.label, this.onTap);
}

class _Actions extends StatelessWidget {
  final List<_Action> children;
  const _Actions({required this.children});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth > 700 ? 6 : (c.maxWidth > 420 ? 4 : 3);
        final w = (c.maxWidth - 8 * (cols - 1)) / cols;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final a in children)
              SizedBox(
                width: w,
                height: 92,
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: a.onTap,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(a.icon, color: cs.primary),
                          const Gap(6),
                          Text(
                            a.label,
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
