import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/firebase/refs.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/app_user.dart';
import '../../core/models/bill_item.dart';
import '../../core/models/records.dart';
import '../../core/services/ledger_repo.dart';
import '../../core/session/perms.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/launch.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/attachments.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../common/apt_loader.dart';

/// Apartment income / expenses with totals per month.
class LedgerPage extends StatelessWidget {
  final String aptId;
  final bool embedded;
  const LedgerPage({super.key, required this.aptId, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    final body = AptLoader(
      aptId: aptId,
      builder: (context, d) {
        if (!Perms.canSeeLedger(d.me, d.apt)) {
          return EmptyState(icon: Icons.lock_rounded, title: context.t('ledger_private'));
        }
        return _Ledger(data: d);
      },
    );
    if (embedded) return body;
    return Scaffold(appBar: AppBar(title: Text(context.t('ledger')), actions: const [ShotButton()]), body: body);
  }
}

class _Ledger extends StatefulWidget {
  final AptData data;
  const _Ledger({required this.data});

  @override
  State<_Ledger> createState() => _LedgerState();
}

class _LedgerState extends State<_Ledger> {
  late final _stream = const LedgerRepo().watch(widget.data.apt.id);
  DateTime? _month = DateTime(DateTime.now().year, DateTime.now().month);
  int _type = 0; // 0 all, 1 income, 2 expense

  void _shareSummary(LedgerTotals t, List<LedgerEntry> list) {
    final label = _month == null ? context.t('all_time') : Dates.monthLabel(_month!, ar: context.isAr);
    final lines = <String>[
      '${widget.data.apt.name} — $label',
      '${context.t('income')}: ${Money.format(t.income)}',
      '${context.t('expense')}: ${Money.format(t.expense)}',
      '${context.t('balance')}: ${Money.format(t.balance)}',
      '',
      ...list.take(30).map((e) =>
          '${e.isIncome ? '+' : '-'} ${e.title}: ${Money.format(e.amount)} (${Dates.day(e.date)})'),
      '',
      '— ${Brand.footer}',
    ];
    Launch.copy(lines.join('\n'));
    showSnack(context, context.t('summary_copied'));
  }

  /// Copies the entries as CSV so they can be pasted into Excel / Sheets.
  void _copyCsv(List<LedgerEntry> list) {
    String q(String v) => '"${v.replaceAll('"', '""')}"';
    final rows = <String>[
      [context.t('date'), context.t('f_type'), context.t('title'), context.t('category'),
              context.t('amount'), context.t('note'), context.t('by')]
          .map(q)
          .join(','),
      for (final e in list)
        [
          Dates.day(e.date),
          context.t(e.isIncome ? 'income' : 'expense'),
          e.title,
          Labels.ledgerCategory(context, e.category),
          e.amount.toStringAsFixed(2),
          e.note,
          e.createdByName,
        ].map(q).join(','),
    ];
    Launch.copy(rows.join('\n'));
    showSnack(context, context.t('csv_copied'));
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      floatingActionButton: d.can(AppPerm.ledger)
          ? FloatingActionButton.extended(
              heroTag: 'add_ledger',
              icon: const Icon(Icons.add_rounded),
              label: Text(context.t('add_entry')),
              onPressed: () => showLedgerEditor(context, d),
            )
          : null,
      body: StreamView<List<LedgerEntry>>(
        stream: _stream,
        builder: (context, all) {
          final months = <String>{for (final e in all) Dates.ym(e.date)}.toList()..sort((a, b) => b.compareTo(a));
          final nowYm = Dates.ym(DateTime.now());
          if (!months.contains(nowYm)) months.insert(0, nowYm);
          final inMonth = _month == null ? all : all.where((e) => Dates.sameMonth(e.date, _month!)).toList();
          final shown = inMonth.where((e) => _type == 0 || (_type == 1) == e.isIncome).toList();
          final t = LedgerTotals.of(inMonth);
          final overall = LedgerTotals.of(all);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Constrained(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 44,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 6),
                            child: ChoiceChip(
                              label: Text(context.t('all_time')),
                              selected: _month == null,
                              onSelected: (_) => setState(() => _month = null),
                            ),
                          ),
                          for (final m in months)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: ChoiceChip(
                                label: Text(Dates.monthLabel(Dates.parseYm(m)!, ar: context.isAr)),
                                selected: _month != null && Dates.ym(_month!) == m,
                                onSelected: (_) => setState(() => _month = Dates.parseYm(m)),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Gap(10),
                    StatGrid(children: [
                      StatTile(
                        label: context.t('income'),
                        value: Money.format(t.income),
                        icon: Icons.south_west_rounded,
                        color: const Color(0xFF2E7D6B),
                      ),
                      StatTile(
                        label: context.t('expense'),
                        value: Money.format(t.expense),
                        icon: Icons.north_east_rounded,
                        color: const Color(0xFFC0563A),
                      ),
                      StatTile(
                        label: context.t('net'),
                        value: Money.format(t.balance),
                        icon: Icons.balance_rounded,
                        color: const Color(0xFF3B6FB6),
                      ),
                      StatTile(
                        label: context.t('cash_box'),
                        value: Money.format(overall.balance),
                        icon: Icons.savings_rounded,
                        color: cs.primary,
                      ),
                    ]),
                    const Gap(10),
                    _Bars(income: t.income, expense: t.expense),
                    const Gap(8),
                    Row(
                      children: [
                        Expanded(
                          child: SegmentedButton<int>(
                            segments: [
                              ButtonSegment(value: 0, label: Text(context.t('f_all'))),
                              ButtonSegment(value: 1, label: Text(context.t('income'))),
                              ButtonSegment(value: 2, label: Text(context.t('expense'))),
                            ],
                            selected: {_type},
                            onSelectionChanged: (s) => setState(() => _type = s.first),
                          ),
                        ),
                        IconButton(
                          tooltip: context.t('copy_summary'),
                          icon: const Icon(Icons.ios_share_rounded),
                          onPressed: () => _shareSummary(t, inMonth),
                        ),
                        IconButton(
                          tooltip: context.t('copy_csv'),
                          icon: const Icon(Icons.table_chart_rounded),
                          onPressed: () => _copyCsv(inMonth),
                        ),
                      ],
                    ),
                    const Gap(10),
                    if (shown.isEmpty)
                      EmptyState(icon: Icons.menu_book_outlined, title: context.t('no_entries')),
                    for (final e in shown)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: ItemActions(
                          shotName: 'ledger',
                          copyText: () => [
                            '${context.t(e.isIncome ? 'income' : 'expense')}: ${e.title}',
                            '${context.t('amount')}: ${Money.format(e.amount)}',
                            '${Labels.ledgerCategory(context, e.category)} · ${Dates.day(e.date)}',
                            if (e.note.isNotEmpty) e.note,
                            d.apt.name,
                          ].join('\n'),
                          onEdit: d.can(AppPerm.ledger) ? () => showLedgerEditor(context, d, edit: e) : null,
                          child: Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: (e.isIncome ? const Color(0xFF2E7D6B) : const Color(0xFFC0563A))
                                  .withValues(alpha: 0.15),
                              child: Icon(
                                e.isIncome ? Icons.south_west_rounded : Icons.north_east_rounded,
                                color: e.isIncome ? const Color(0xFF2E7D6B) : const Color(0xFFC0563A),
                              ),
                            ),
                            title: Text(e.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text([
                              Labels.ledgerCategory(context, e.category),
                              Dates.day(e.date),
                              if (e.createdByName.isNotEmpty) e.createdByName,
                            ].join(' · ')),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (e.attachmentsCount > 0)
                                  const Padding(
                                    padding: EdgeInsetsDirectional.only(end: 4),
                                    child: Icon(Icons.attach_file_rounded, size: 16),
                                  ),
                                Text(
                                  '${e.isIncome ? '+' : '-'}${Money.format(e.amount)}',
                                  textDirection: TextDirection.ltr,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: e.isIncome ? const Color(0xFF2E7D6B) : const Color(0xFFC0563A),
                                  ),
                                ),
                              ],
                            ),
                            onTap: () => showLedgerEditor(context, d, edit: e),
                          ),
                          ),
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
}

class _Bars extends StatelessWidget {
  final double income;
  final double expense;
  const _Bars({required this.income, required this.expense});

  @override
  Widget build(BuildContext context) {
    final max = [income, expense, 1.0].reduce((a, b) => a > b ? a : b);
    Widget bar(String label, double v, Color c) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(width: 70, child: Text(label, style: const TextStyle(fontSize: 12))),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: v / max),
                duration: const Duration(milliseconds: 600),
                builder: (context, x, _) => LinearProgressIndicator(
                  value: x,
                  minHeight: 12,
                  color: c,
                  backgroundColor: c.withValues(alpha: 0.12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            bar(context.t('income'), income, const Color(0xFF2E7D6B)),
            bar(context.t('expense'), expense, const Color(0xFFC0563A)),
          ],
        ),
      ),
    );
  }
}

const _ledgerCats = ['rent', 'electricity', 'internet', 'water', 'gas', 'phone', 'cleaning', 'maintenance', 'furniture', 'other'];

Future<void> showLedgerEditor(BuildContext context, AptData d, {LedgerEntry? edit}) =>
    showAppSheet<void>(context, _Editor(data: d, edit: edit));

class _Editor extends StatefulWidget {
  final AptData data;
  final LedgerEntry? edit;
  const _Editor({required this.data, this.edit});

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final _form = GlobalKey<FormState>();
  late final e = widget.edit;
  late bool _income = e?.isIncome ?? false;
  late final _title = TextEditingController(text: e?.title ?? '');
  late final _amount = TextEditingController(
    text: e == null ? '' : e!.amount.toStringAsFixed(e!.amount % 1 == 0 ? 0 : 2),
  );
  late final _note = TextEditingController(text: e?.note ?? '');
  late String _cat = e?.category ?? 'other';
  late DateTime _date = e?.date ?? DateTime.now();
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final data = {
      'type': _income ? 'income' : 'expense',
      'title': _title.text.trim(),
      'amount': Money.parse(_amount.text)!,
      'category': _cat,
      'date': Timestamp.fromDate(_date),
      'note': _note.text.trim(),
    };
    const repo = LedgerRepo();
    if (e == null) {
      await repo.add(widget.data.apt.id, widget.data.me, data);
    } else {
      await repo.update(widget.data.apt.id, widget.data.me, e!.id, data);
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final cs = Theme.of(context).colorScheme;
    final readOnly = !d.can(AppPerm.ledger);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.t(e == null ? 'add_entry' : (readOnly ? 'entry' : 'edit_entry')),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const Gap(12),
            IgnorePointer(
              ignoring: readOnly,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(value: true, icon: const Icon(Icons.south_west_rounded), label: Text(context.t('income'))),
                      ButtonSegment(value: false, icon: const Icon(Icons.north_east_rounded), label: Text(context.t('expense'))),
                    ],
                    selected: {_income},
                    onSelectionChanged: (s) => setState(() => _income = s.first),
                  ),
                  const Gap(12),
                  TextFormField(
                    controller: _title,
                    decoration: InputDecoration(labelText: context.t('title')),
                    validator: (v) => (v == null || v.trim().isEmpty) ? context.t('v_required') : null,
                  ),
                  const Gap(10),
                  AmountField(controller: _amount, label: context.t('amount')),
                  const Gap(10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final c in _ledgerCats)
                        ChoiceChip(
                          avatar: Icon(Labels.categoryIcon(BillCategoryX.parse(c)), size: 16),
                          label: Text(Labels.ledgerCategory(context, c)),
                          selected: _cat == c,
                          onSelected: (_) => setState(() => _cat = c),
                        ),
                    ],
                  ),
                  const Gap(10),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.event_rounded),
                    label: Text(Dates.day(_date)),
                    onPressed: () async {
                      final x = await showDatePicker(
                        context: context,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(DateTime.now().year + 2),
                        initialDate: _date,
                      );
                      if (x != null) setState(() => _date = x);
                    },
                  ),
                  const Gap(10),
                  TextFormField(
                    controller: _note,
                    maxLines: 2,
                    decoration: InputDecoration(labelText: context.t('note_optional')),
                  ),
                ],
              ),
            ),
            if (e != null) ...[
              const Gap(12),
              Text(context.t('files'), style: const TextStyle(fontWeight: FontWeight.w700)),
              const Gap(6),
              AttachmentStrip(
                ownerPath: Refs.ledgerCol(d.apt.id).doc(e!.id).path,
                ownerDoc: Refs.ledgerCol(d.apt.id).doc(e!.id),
                actor: d.me,
                canAdd: d.can(AppPerm.ledger),
                canDelete: d.can(AppPerm.ledger),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(context.t('files_after_save'),
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ),
            if (!readOnly) ...[
              const Gap(16),
              FilledButton(onPressed: _busy ? null : _save, child: Text(context.t('save'))),
              if (e != null)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: cs.error),
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: Text(context.t('delete')),
                  onPressed: () async {
                    final ok = await confirm(context,
                        title: context.t('delete_entry_q'), danger: true, okText: context.t('delete'));
                    if (!ok) return;
                    await const LedgerRepo().delete(d.apt.id, d.me, e!);
                    if (context.mounted) Navigator.pop(context);
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }
}
