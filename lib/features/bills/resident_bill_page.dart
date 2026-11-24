import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/app_user.dart';
import '../../core/models/bill_item.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/bills_repo.dart';
import '../../core/utils/launch.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../common/apt_loader.dart';
import 'bill_sheet.dart';
import 'bill_tile.dart';
import 'statement.dart';
import '../../core/l10n/labels.dart';
import '../../core/utils/dates.dart';
import '../common/user_admin.dart';
import '../payments/receipts_pages.dart';
import 'pay_sheet.dart';

/// One resident's bill. Used by the resident ("my bill") and by the manager.
class ResidentBillPage extends StatelessWidget {
  final String aptId;
  final String userId;
  final bool embedded; // inside the home shell (no own AppBar)
  const ResidentBillPage({
    super.key,
    required this.aptId,
    required this.userId,
    this.embedded = false,
  });

  @override
  Widget build(BuildContext context) {
    final body = AptLoader(
      aptId: aptId,
      builder: (context, d) {
        final r = d.residentById(userId);
        if (r == null) {
          return EmptyState(icon: Icons.person_off_rounded, title: context.t('not_found'));
        }
        if (!d.canManage && d.me.id != r.id) {
          return EmptyState(icon: Icons.lock_rounded, title: context.t('no_access'));
        }
        return _BillView(data: d, resident: r, embedded: embedded);
      },
    );
    if (embedded) return body;
    return Scaffold(appBar: AppBar(title: Text(context.t('bill')), actions: const [ShotButton()]), body: body);
  }
}

class _BillView extends StatefulWidget {
  final AptData data;
  final AppUser resident;
  final bool embedded;
  const _BillView({required this.data, required this.resident, required this.embedded});

  @override
  State<_BillView> createState() => _BillViewState();
}

class _BillViewState extends State<_BillView> {
  static const _repo = BillsRepo();
  late Stream<List<BillItem>> _debit;
  late Stream<List<BillItem>> _credit;
  bool _showCredit = false;
  BillFilter _filter = BillFilter.all;
  BillCategory? _cat;

  @override
  void initState() {
    super.initState();
    _debit = _repo.watch(widget.resident.id);
    _credit = _repo.watch(widget.resident.id, credit: true);
  }

  Future<void> _remind() async {
    final r = widget.resident;
    final phone = r.whatsapp.isNotEmpty ? r.whatsapp : r.phoneNumber;
    if (phone.isEmpty) {
      showSnack(context, context.t('no_phone'), error: true);
      return;
    }
    final msg = context.tf('remind_msg', {
      'name': r.displayName,
      'amount': Money.format(r.netDue),
      'apt': widget.data.apt.name,
    });
    await Launch.whatsapp(phone, msg);
  }

  /// Manager clears a resident's forgotten PIN; the resident sets a new one.
  Future<void> _resetPin() async {
    final r = widget.resident;
    final ok = await confirm(
      context,
      title: context.t('pin_reset_q'),
      message: context.tf('pin_reset_msg', {'name': r.displayName}),
      okText: context.t('pin_reset'),
    );
    if (!ok || !mounted) return;
    try {
      await const AuthService().resetPinFor(widget.data.me, r);
      if (mounted) showSnack(context, context.t('pin_reset_done'));
    } catch (_) {
      if (mounted) showSnack(context, context.t('err_generic'), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final r = widget.resident;
    return Scaffold(
      floatingActionButton: d.canManage
          ? FloatingActionButton.extended(
              heroTag: 'add_${r.id}',
              icon: const Icon(Icons.add_rounded),
              label: Text(context.t(_showCredit ? 'add_credit' : 'add_bill')),
              onPressed: () => context.push(
                '/apt/${d.apt.id}/bill/new?user=${r.id}${_showCredit ? '&credit=1' : ''}',
              ),
            )
          : null,
      body: StreamBuilder<List<BillItem>>(
        stream: _showCredit ? _credit : _debit,
        builder: (context, snap) {
          final all = snap.data ?? const <BillItem>[];
          final list = applyBillFilter(all, _filter, _cat);
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Constrained(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _SummaryCard(resident: r),
                        if (r.netDue > 0.009 && (d.canManage && r.id != d.me.id || r.id == d.me.id)) ...[
                          const Gap(10),
                          FilledButton.icon(
                            icon: Icon(r.id == d.me.id ? Icons.payments_rounded : Icons.add_card_rounded),
                            label: Text(context.t(r.id == d.me.id ? 'pay_all' : 'collect')),
                            onPressed: () => r.id == d.me.id
                                ? showPaySheet(context, total: r.netDue, me: d.me, apt: d.apt)
                                : showCollectSheet(context, d, resident: r),
                          ),
                        ],
                        if (d.canManage && r.id != d.me.id) ...[
                          const Gap(10),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  icon: const Icon(Icons.chat_rounded),
                                  label: Text(context.t('remind_whatsapp')),
                                  onPressed: _remind,
                                ),
                              ),
                              const Gap(8),
                              Expanded(
                                child: OutlinedButton.icon(
                                  icon: const Icon(Icons.manage_accounts_rounded),
                                  label: Text(context.t('edit_resident')),
                                  onPressed: () => context.push('/apt/${d.apt.id}/resident/${r.id}/edit'),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (d.canManage && r.id != d.me.id && r.hasPin &&
                            (d.me.isPlatformOwner || r.role.rank < d.me.role.rank))
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton.icon(
                              icon: const Icon(Icons.lock_reset_rounded),
                              label: Text(context.t('pin_reset')),
                              onPressed: _resetPin,
                            ),
                          ),
                        if (canDeleteUser(d.me, r, apt: d.apt))
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton.icon(
                              style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                              icon: const Icon(Icons.person_remove_rounded),
                              label: Text(context.t('stop_or_delete')),
                              onPressed: () => showDeleteUserFlow(context, me: d.me, target: r),
                            ),
                          ),
                        const Gap(8),
                        TextButton.icon(
                          icon: const Icon(Icons.description_rounded),
                          label: Text(context.t('statement')),
                          onPressed: () => showStatementSheet(
                            context,
                            resident: r,
                            apartmentName: d.apt.name,
                            sendToPhone: r.id == d.me.id
                                ? null
                                : (r.whatsapp.isNotEmpty ? r.whatsapp : r.phoneNumber),
                          ),
                        ),
                        const Gap(6),
                        SegmentedButton<bool>(
                          segments: [
                            ButtonSegment(
                              value: false,
                              icon: const Icon(Icons.receipt_long_rounded),
                              label: Text(context.t('debits')),
                            ),
                            ButtonSegment(
                              value: true,
                              icon: const Icon(Icons.savings_rounded),
                              label: Text(context.t('credits')),
                            ),
                          ],
                          selected: {_showCredit},
                          onSelectionChanged: (s) => setState(() => _showCredit = s.first),
                        ),
                        const Gap(10),
                        BillFilterBar(
                          value: _filter,
                          onChanged: (f) => setState(() => _filter = f),
                          category: _cat,
                          onCategory: (c) => setState(() => _cat = c),
                        ),
                        const Gap(6),
                      ],
                    ),
                  ),
                ),
              ),
              if (snap.hasError)
                SliverFillRemaining(hasScrollBody: false, child: ErrorView(snap.error))
              else if (!snap.hasData)
                const SliverFillRemaining(hasScrollBody: false, child: LoadingView())
              else if (list.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: _showCredit ? Icons.savings_outlined : Icons.receipt_long_outlined,
                    title: context.t(_showCredit ? 'no_credits' : 'no_items'),
                    message: all.isEmpty ? null : context.t('try_other_filter'),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                  sliver: SliverList.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Gap(8),
                    itemBuilder: (context, i) {
                      final it = list[i];
                      return Constrained(
                        child: ItemActions(
                          shotName: 'bill',
                          copyText: () => [
                            '${Labels.category(context, it.category)}: ${it.recordName}',
                            '${context.t('amount')}: ${Money.format(it.recordMoneyValue)}',
                            if (it.paidAmount > 0.009) '${context.t('paid_part')}: ${Money.format(it.paidAmount)}',
                            if (it.remaining > 0.009) '${context.t('statement_net')}: ${Money.format(it.remaining)}',
                            if (it.dueDate != null) '${context.t('due')}: ${Dates.day(it.dueDate)}',
                            if (it.note.isNotEmpty) it.note,
                            '${r.displayName} · ${d.apt.name}',
                          ].join('\n'),
                          onEdit: d.canManage
                              ? () => context.push(
                                    '/apt/${d.apt.id}/bill/edit',
                                    extra: BillEditArgs(item: it, credit: _showCredit),
                                  )
                              : null,
                          child: BillTile(
                          item: it,
                          index: i,
                          credit: _showCredit,
                          onTap: () => showBillSheet(
                            context,
                            item: it,
                            me: d.me,
                            apt: d.apt,
                            canManage: d.canManage,
                            credit: _showCredit,
                            residentName: r.displayName,
                          ),
                          onColorTap: (d.canManage || d.me.id == r.id)
                              ? () async {
                                  final c = await pickItemColor(context, current: it.colorValue);
                                  if (c == null) return;
                                  await _repo.setColor(it, c == -1 ? null : c, credit: _showCredit);
                                }
                              : null,
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final AppUser resident;
  const _SummaryCard({required this.resident});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final due = resident.netDue;
    final clear = due <= 0.009;
    return Card(
      color: clear ? const Color(0xFF2E7D6B) : cs.primary,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              resident.displayName,
              style: TextStyle(color: cs.onPrimary.withValues(alpha: 0.85)),
            ),
            const Gap(4),
            Text(
              context.t(clear ? 'all_clear' : 'you_owe'),
              style: TextStyle(color: cs.onPrimary, fontWeight: FontWeight.w600),
            ),
            const Gap(4),
            MoneyText(
              clear ? 0 : due,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(color: cs.onPrimary),
            ),
            const Gap(10),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                _mini(context, context.t('owed_total'), resident.totalMoneyOwed),
                _mini(context, context.t('credits'), resident.totalOwnedMoney),
                _mini(context, context.t('lifetime'), resident.totalDebitMoney),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _mini(BuildContext context, String label, double v) {
    final on = Theme.of(context).colorScheme.onPrimary;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$label: ', style: TextStyle(color: on.withValues(alpha: 0.75), fontSize: 12)),
          TextSpan(
            text: Money.format(v),
            style: TextStyle(color: on, fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
