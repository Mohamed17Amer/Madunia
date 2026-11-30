import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/io/table_export.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/app_user.dart';
import '../../core/models/deposit.dart';
import '../../core/services/deposits_repo.dart';
import '../../core/session/perms.dart';
import '../../core/utils/arabic.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../common/apt_loader.dart';

/// Security deposits per person — visible to the apartment manager only.
class DepositsPage extends StatelessWidget {
  final String aptId;
  const DepositsPage({super.key, required this.aptId});

  @override
  Widget build(BuildContext context) => AptLoader(
    aptId: aptId,
    builder: (context, d) {
      if (!Perms.canSeeDeposits(d.me, d.apt)) {
        return Scaffold(
          appBar: AppBar(title: Text(context.t('deposits'))),
          body: EmptyState(icon: Icons.lock_rounded, title: context.t('no_access')),
        );
      }
      return _DepositsView(data: d);
    },
  );
}

class _DepositsView extends StatefulWidget {
  final AptData data;
  const _DepositsView({required this.data});

  @override
  State<_DepositsView> createState() => _DepositsViewState();
}

class _DepositsViewState extends State<_DepositsView> {
  late final _stream = const DepositsRepo().watch(widget.data.apt.id);
  String _q = '';
  String _f = 'held'; // held | closed | all

  ExportTable _table(List<Deposit> list) => ExportTable(
    title: '${context.t('deposits')} — ${widget.data.apt.name}',
    headers: [context.t('imp_person'), context.t('amount'), context.t('dep_held'), context.t('dep_refunded'), context.t('dep_deducted'), context.t('imp_date'), context.t('note')],
    rows: [
      for (final x in list)
        [x.userName, Money.format(x.amount, withCurrency: false), Money.format(x.held, withCurrency: false), Money.format(x.refunded, withCurrency: false), Money.format(x.deducted, withCurrency: false), Dates.day(x.paidOn), [x.note, x.deductionNote].where((s) => s.isNotEmpty).join(' | ')],
    ],
    footer: ['${context.t('dep_total_held')}: ${Money.format(list.fold(0.0, (s, x) => s + x.held))}'],
  );

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    return StreamBuilder<List<Deposit>>(
      stream: _stream,
      builder: (context, snap) {
        final all = snap.data ?? const <Deposit>[];
        final q = Arabic.normalize(_q);
        final list = all.where((x) {
          if (_f == 'held' && x.closed) return false;
          if (_f == 'closed' && !x.closed) return false;
          return q.isEmpty || Arabic.normalize('${x.userName} ${x.note}').contains(q);
        }).toList();
        final held = all.fold(0.0, (s, x) => s + x.held);
        return Scaffold(
          appBar: AppBar(
            title: Text(context.t('deposits')),
            actions: [
              IconButton(
                tooltip: context.t('export'),
                icon: const Icon(Icons.ios_share_rounded),
                onPressed: () => showExportSheet(context, _table(list), fileBase: 'deposits'),
              ),
              const ShotButton(name: 'deposits'),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'add_deposit',
            icon: const Icon(Icons.add_rounded),
            label: Text(context.t('dep_add')),
            onPressed: () => _editor(context, d),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Constrained(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.lock_person_rounded),
                        title: Text(context.t('dep_total_held')),
                        subtitle: Text(context.t('dep_private_hint')),
                        trailing: MoneyText(held, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const Gap(8),
                    TextField(
                      decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: context.t('search')),
                      onChanged: (v) => setState(() => _q = v),
                    ),
                    const Gap(8),
                    ChoiceRow<String>(
                      values: const ['held', 'closed', 'all'],
                      selected: _f,
                      label: (v) => context.t('dep_f_$v'),
                      onChanged: (v) => setState(() => _f = v),
                    ),
                    const Gap(8),
                    if (list.isEmpty)
                      EmptyState(icon: Icons.savings_outlined, title: context.t('dep_none')),
                    for (final x in list)
                      ItemActions(
                        copyText: () => '${x.userName}: ${Money.format(x.amount)} (${context.t('dep_held')} ${Money.format(x.held)})',
                        onEdit: () => _editor(context, d, edit: x),
                        onDelete: () async {
                          if (await confirm(context, title: context.t('delete_q'), danger: true)) {
                            await const DepositsRepo().delete(d.apt.id, d.me, x);
                          }
                        },
                        shotName: 'deposit',
                        child: Card(
                          child: ListTile(
                            leading: Icon(x.closed ? Icons.task_alt_rounded : Icons.savings_rounded),
                            title: Text(x.userName),
                            subtitle: Text([
                              '${context.t('amount')}: ${Money.format(x.amount)}',
                              if (x.refunded > 0) '${context.t('dep_refunded')}: ${Money.format(x.refunded)}',
                              if (x.deducted > 0) '${context.t('dep_deducted')}: ${Money.format(x.deducted)}',
                              if (x.paidOn != null) Dates.day(x.paidOn),
                              if (x.note.isNotEmpty) x.note,
                              if (x.deductionNote.isNotEmpty) x.deductionNote,
                            ].join('\n')),
                            isThreeLine: true,
                            trailing: x.closed
                                ? Pill(context.t('dep_closed'), color: Colors.green)
                                : TextButton(
                                    onPressed: () => _settle(context, d, x),
                                    child: Text(context.t('dep_settle')),
                                  ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _editor(BuildContext context, AptData d, {Deposit? edit}) async {
    final people = d.residents.where((r) => r.active).toList();
    String? uid = edit?.userId ?? (people.isEmpty ? null : people.first.id);
    final amount = TextEditingController(text: edit == null ? '' : Money.format(edit.amount, withCurrency: false).replaceAll(',', ''));
    final note = TextEditingController(text: edit?.note ?? '');
    var method = edit?.method ?? 'cash';
    var date = edit?.paidOn ?? DateTime.now();
    final form = GlobalKey<FormState>();
    await showAppSheet<void>(
      context,
      StatefulBuilder(
        builder: (context, set) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.t(edit == null ? 'dep_add' : 'edit'), style: Theme.of(context).textTheme.titleLarge),
                const Gap(10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final r in people)
                      ChoiceChip(label: Text(r.displayName), selected: uid == r.id, onSelected: (_) => set(() => uid = r.id)),
                  ],
                ),
                const Gap(10),
                AmountField(controller: amount, label: context.t('amount')),
                const Gap(8),
                ChoiceRow<String>(
                  values: const ['cash', 'instapay', 'wallet', 'bank'],
                  selected: method,
                  label: (m) => Labels.method(context, m),
                  icon: Labels.methodIcon,
                  onChanged: (m) => set(() => method = m),
                ),
                const Gap(8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.event_rounded),
                  label: Text(Dates.day(date)),
                  onPressed: () async {
                    final x = await showDatePicker(context: context, firstDate: DateTime(2015), lastDate: DateTime(2100), initialDate: date);
                    if (x != null) set(() => date = x);
                  },
                ),
                const Gap(8),
                TextField(controller: note, decoration: InputDecoration(labelText: context.t('note_optional'))),
                const Gap(14),
                FilledButton(
                  onPressed: () async {
                    if (uid == null || !form.currentState!.validate()) return;
                    final who = d.residentById(uid!);
                    await const DepositsRepo().save(d.apt.id, d.me, id: edit?.id, data: {
                      'userId': uid,
                      'userName': who?.displayName ?? '',
                      'amount': Money.parse(amount.text)!,
                      'method': method,
                      'paidOn': Timestamp.fromDate(date),
                      'note': note.text.trim(),
                    });
                    if (context.mounted) Navigator.pop(context);
                  },
                  child: Text(context.t('save')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _settle(BuildContext context, AptData d, Deposit x) async {
    final refund = TextEditingController(text: Money.format(x.held, withCurrency: false).replaceAll(',', ''));
    final deduct = TextEditingController(text: '0');
    final note = TextEditingController();
    await showAppSheet<void>(
      context,
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${context.t('dep_settle')} — ${x.userName}', style: Theme.of(context).textTheme.titleLarge),
            Text('${context.t('dep_held')}: ${Money.format(x.held)}'),
            const Gap(10),
            AmountField(controller: refund, label: context.t('dep_refund_now'), allowZero: true),
            const Gap(8),
            AmountField(controller: deduct, label: context.t('dep_deduct_now'), allowZero: true),
            const Gap(8),
            TextField(controller: note, decoration: InputDecoration(labelText: context.t('dep_deduct_reason'))),
            const Gap(14),
            FilledButton(
              onPressed: () async {
                final r = Money.parse(refund.text) ?? 0;
                final k = Money.parse(deduct.text) ?? 0;
                if (r < 0 || k < 0 || r + k > x.held + 0.009) {
                  showSnack(context, context.t('dep_too_much'), error: true);
                  return;
                }
                await const DepositsRepo().settle(d.apt.id, d.me, x, refund: r, deduct: k, note: note.text);
                if (context.mounted) Navigator.pop(context);
              },
              child: Text(context.t('save')),
            ),
          ],
        ),
      ),
    );
  }
}
