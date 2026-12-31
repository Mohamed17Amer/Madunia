import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/firebase/refs.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/apartment.dart';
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
  int _year = DateTime.now().year;
  int? _month; // null = the whole year
  int _type = 0; // 0 all, 1 income, 2 expense

  static const _green = Color(0xFF2E7D6B);
  static const _red = Color(0xFFC0563A);

  /// Managers and anyone with the ledger power see and edit everything.
  bool get _staff => widget.data.can(AppPerm.ledger);

  String _scopeLabel(int year) =>
      _month == null ? '$year' : Dates.monthLabel(DateTime(year, _month!), ar: context.isAr);

  void _shareSummary(int year, LedgerTotals t, List<LedgerEntry> list, {required bool details}) {
    final lines = <String>[
      '${widget.data.apt.name} — ${_scopeLabel(year)}',
      '${context.t('income')}: ${Money.format(t.income)}',
      '${context.t('expense')}: ${Money.format(t.expense)}',
      '${context.t('balance')}: ${Money.format(t.balance)}',
      if (details) ...[
        '',
        ...list.take(40).map((e) =>
            '${e.isIncome ? '+' : '-'} ${e.title}: ${Money.format(e.amount)} (${Dates.day(e.date)})'),
      ],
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
    final apt = d.apt;
    final cs = Theme.of(context).colorScheme;
    final nowYear = DateTime.now().year;
    final yearOpen = !apt.ledgerYear(_year).closed;
    return Scaffold(
      floatingActionButton: _staff && yearOpen
          ? FloatingActionButton.extended(
              heroTag: 'add_ledger',
              icon: const Icon(Icons.add_rounded),
              label: Text(context.t('add_entry')),
              onPressed: () => showLedgerEditor(context, d, year: _year),
            )
          : null,
      body: StreamView<List<LedgerEntry>>(
        stream: _stream,
        builder: (context, all) {
          var years = <int>{for (final e in all) e.date.year, nowYear}.toList()..sort((a, b) => b.compareTo(a));
          if (!_staff) years = years.where((y) => apt.ledgerYear(y).residentSees).toList();
          if (years.isEmpty) {
            return EmptyState(icon: Icons.lock_rounded, title: context.t('ledger_private'));
          }
          final year = years.contains(_year) ? _year : years.first;
          final ys = apt.ledgerYear(year);
          final showTotals = _staff || ys.showTotals;
          final showDetails = _staff || ys.showDetails;
          final inYear = all.where((e) => e.date.year == year).toList();
          final months = <int>{for (final e in inYear) e.date.month}.toList()..sort((a, b) => b.compareTo(a));
          final month = months.contains(_month) ? _month : null;
          final scope = month == null ? inYear : inYear.where((e) => e.date.month == month).toList();
          final shown = scope.where((e) => _type == 0 || (_type == 1) == e.isIncome).toList();
          final t = LedgerTotals.of(scope);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Constrained(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1) the year
                    SizedBox(
                      height: 44,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          for (final y in years)
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: ChoiceChip(
                                avatar: apt.ledgerYear(y).closed ? const Icon(Icons.lock_rounded, size: 16) : null,
                                label: Text('$y'),
                                selected: y == year,
                                onSelected: (_) => setState(() {
                                  _year = y;
                                  _month = null;
                                }),
                              ),
                            ),
                        ],
                      ),
                    ),
                    // 2) manager: how this year is shared + its settings
                    if (_staff) ...[
                      const Gap(4),
                      Card(
                        child: ListTile(
                          leading: Icon(ys.closed ? Icons.lock_rounded : Icons.lock_open_rounded,
                              color: ys.closed ? cs.error : _green),
                          title: Text(ys.closed
                              ? context.tf('ledger_year_closed_by', {
                                  'name': ys.closedByName,
                                  'date': ys.closedAt == null ? '' : Dates.day(ys.closedAt!),
                                })
                              : context.t('ledger_year_open')),
                          subtitle: Text(!ys.visible
                              ? context.t('ledger_vis_hidden')
                              : [
                                  context.t('ledger_vis_shown'),
                                  if (ys.showTotals) context.t('ledger_show_totals'),
                                  if (ys.showDetails) context.t('ledger_show_details'),
                                ].join(' · ')),
                          trailing: const Icon(Icons.tune_rounded),
                          onTap: () => showAppSheet<void>(
                            context,
                            _YearSheet(data: d, year: year, totals: LedgerTotals.of(inYear)),
                            scroll: true,
                          ),
                        ),
                      ),
                    ],
                    // 3) the month (optional)
                    if (months.isNotEmpty) ...[
                      const Gap(6),
                      SizedBox(
                        height: 40,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: ChoiceChip(
                                label: Text(context.t('ledger_whole_year')),
                                selected: month == null,
                                onSelected: (_) => setState(() => _month = null),
                              ),
                            ),
                            for (final m in months)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(end: 6),
                                child: ChoiceChip(
                                  label: Text(Dates.monthLabel(DateTime(year, m), ar: context.isAr)),
                                  selected: month == m,
                                  onSelected: (_) => setState(() => _month = m),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const Gap(10),
                    if (showTotals)
                      StatGrid(children: [
                        StatTile(label: context.t('income'), value: Money.format(t.income),
                            icon: Icons.south_west_rounded, color: _green),
                        StatTile(label: context.t('expense'), value: Money.format(t.expense),
                            icon: Icons.north_east_rounded, color: _red),
                        StatTile(label: context.t('net'), value: Money.format(t.balance),
                            icon: Icons.balance_rounded, color: const Color(0xFF3B6FB6)),
                        if (_staff)
                          StatTile(label: context.t('cash_box'), value: Money.format(LedgerTotals.of(all).balance),
                              icon: Icons.savings_rounded, color: cs.primary),
                      ]),
                    if (!showDetails) ...[
                      const Gap(16),
                      EmptyState(icon: Icons.visibility_off_rounded, title: context.t('ledger_details_hidden')),
                    ] else ...[
                      const Gap(10),
                      Row(
                        children: [
                          Expanded(
                            child: SegmentedButton<int>(
                              showSelectedIcon: false,
                              segments: [
                                ButtonSegment(value: 0, label: Text(context.t('f_all'))),
                                ButtonSegment(value: 1, label: Text(context.t('income'))),
                                ButtonSegment(value: 2, label: Text(context.t('expense'))),
                              ],
                              selected: {_type},
                              onSelectionChanged: (s) => setState(() => _type = s.first),
                            ),
                          ),
                          PopupMenuButton<String>(
                            icon: const Icon(Icons.ios_share_rounded),
                            onSelected: (v) => v == 'csv'
                                ? _copyCsv(scope)
                                : _shareSummary(year, t, scope, details: true),
                            itemBuilder: (_) => [
                              PopupMenuItem(value: 'sum', child: Text(context.t('copy_summary'))),
                              PopupMenuItem(value: 'csv', child: Text(context.t('copy_csv'))),
                            ],
                          ),
                        ],
                      ),
                      const Gap(10),
                      if (shown.isEmpty)
                        EmptyState(icon: Icons.menu_book_outlined, title: context.t('no_entries')),
                      for (final e in shown) _entryTile(context, d, e, editable: _staff && !ys.closed),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _entryTile(BuildContext context, AptData d, LedgerEntry e, {required bool editable}) {
    final color = e.isIncome ? _green : _red;
    return Padding(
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
        onEdit: editable ? () => showLedgerEditor(context, d, edit: e) : null,
        child: Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.15),
              child: Icon(e.isIncome ? Icons.south_west_rounded : Icons.north_east_rounded, color: color),
            ),
            title: Text(e.title, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text([
              Labels.ledgerCategory(context, e.category),
              Dates.day(e.date),
              if (_staff && e.createdByName.isNotEmpty) e.createdByName,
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
                  style: TextStyle(fontWeight: FontWeight.w800, color: color),
                ),
              ],
            ),
            onTap: () => showLedgerEditor(context, d, edit: e),
          ),
        ),
      ),
    );
  }
}

/// Manager: who sees this year, and close / reopen it.
class _YearSheet extends StatefulWidget {
  final AptData data;
  final int year;
  final LedgerTotals totals;
  const _YearSheet({required this.data, required this.year, required this.totals});

  @override
  State<_YearSheet> createState() => _YearSheetState();
}

class _YearSheetState extends State<_YearSheet> {
  late final LedgerYear y = widget.data.apt.ledgerYear(widget.year);
  late bool _visible = y.visible;
  late bool _details = y.showDetails;
  late bool _totals = y.showTotals;
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    await const LedgerRepo().setYear(widget.data.apt.id, widget.data.me, widget.year, {
      'visible': _visible,
      'showDetails': _details,
      'showTotals': _totals,
    });
    if (mounted) Navigator.pop(context);
  }

  Future<void> _toggleClosed() async {
    final d = widget.data;
    final ok = await confirm(
      context,
      title: context.tf(y.closed ? 'ledger_reopen_q' : 'ledger_close_q', {'year': widget.year}),
      message: context.t(y.closed ? 'ledger_reopen_msg' : 'ledger_close_msg'),
      okText: context.t(y.closed ? 'ledger_reopen' : 'ledger_close'),
      danger: !y.closed,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    if (y.closed) {
      await const LedgerRepo().reopenYear(d.apt.id, d.me, widget.year);
    } else {
      await const LedgerRepo().closeYear(d.apt.id, d.me, widget.year, widget.totals);
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.totals;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(context.tf('ledger_year_settings', {'year': widget.year}), style: Theme.of(context).textTheme.titleLarge),
          const Gap(4),
          Text(
            '${context.t('income')} ${Money.format(t.income)} · ${context.t('expense')} ${Money.format(t.expense)} · ${context.t('net')} ${Money.format(t.balance)}',
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
          const Gap(12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _visible,
            onChanged: (v) => setState(() => _visible = v),
            title: Text(context.t('ledger_vis_residents')),
            subtitle: Text(context.t('ledger_vis_residents_hint')),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _visible && _totals,
            onChanged: _visible ? (v) => setState(() => _totals = v) : null,
            title: Text(context.t('ledger_show_totals')),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _visible && _details,
            onChanged: _visible ? (v) => setState(() => _details = v) : null,
            title: Text(context.t('ledger_show_details')),
            subtitle: Text(context.t('ledger_show_details_hint')),
          ),
          const Gap(8),
          FilledButton(onPressed: _busy ? null : _save, child: Text(context.t('save'))),
          const Gap(8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: y.closed ? null : cs.error),
            icon: Icon(y.closed ? Icons.lock_open_rounded : Icons.lock_rounded),
            label: Text(context.t(y.closed ? 'ledger_reopen' : 'ledger_close')),
            onPressed: _busy ? null : _toggleClosed,
          ),
        ],
      ),
    );
  }
}

const _ledgerCats = ['rent', 'electricity', 'internet', 'water', 'gas', 'phone', 'cleaning', 'maintenance', 'furniture', 'other'];

Future<void> showLedgerEditor(BuildContext context, AptData d, {LedgerEntry? edit, int? year}) =>
    showAppSheet<void>(context, _Editor(data: d, edit: edit, year: year));

class _Editor extends StatefulWidget {
  final AptData data;
  final LedgerEntry? edit;
  /// Year picked in the book: a new entry in a past year starts on its last day.
  final int? year;
  const _Editor({required this.data, this.edit, this.year});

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
  late DateTime _date = e?.date ??
      (widget.year == null || widget.year == DateTime.now().year ? DateTime.now() : DateTime(widget.year!, 12, 31));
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
    if (widget.data.apt.ledgerYear(_date.year).closed) {
      showSnack(context, context.tf('ledger_year_locked', {'year': _date.year}), error: true);
      return;
    }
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
    final yearClosed = e != null && d.apt.ledgerYear(e!.date.year).closed;
    final readOnly = !d.can(AppPerm.ledger) || yearClosed;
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
            if (yearClosed)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(context.tf('ledger_year_locked', {'year': e!.date.year}),
                    style: TextStyle(color: cs.error)),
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
                canAdd: !readOnly,
                canDelete: !readOnly,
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
