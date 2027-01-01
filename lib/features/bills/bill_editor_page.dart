import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/app_user.dart';
import '../../core/models/bill_item.dart';
import '../../core/services/bills_repo.dart';
import '../../core/services/ledger_repo.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../common/apt_loader.dart';
import 'bill_sheet.dart';

enum _Mode { each, split, custom }

/// Add a line to one or many residents (rent, electricity split, ...),
/// or edit one existing line.
class BillEditorPage extends StatelessWidget {
  final String aptId;
  final String? presetUserId;
  final BillEditArgs? edit;
  final bool credit;
  final bool startSplit;
  const BillEditorPage({
    super.key,
    required this.aptId,
    this.presetUserId,
    this.edit,
    this.credit = false,
    this.startSplit = false,
  });

  @override
  Widget build(BuildContext context) {
    final isCredit = edit?.credit ?? credit;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t(edit != null
            ? 'edit_item'
            : (isCredit ? 'add_credit' : 'add_bill'))),
        actions: const [ShotButton()],
      ),
      body: AptLoader(
        aptId: aptId,
        requirePerm: AppPerm.bills,
        builder: (context, d) => _Editor(
          data: d,
          presetUserId: presetUserId,
          edit: edit?.item,
          credit: isCredit,
          startSplit: startSplit,
        ),
      ),
    );
  }
}

class _Editor extends StatefulWidget {
  final AptData data;
  final String? presetUserId;
  final BillItem? edit;
  final bool credit;
  final bool startSplit;
  const _Editor({
    required this.data,
    required this.presetUserId,
    required this.edit,
    required this.credit,
    this.startSplit = false,
  });

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.edit?.recordName ?? '');
  late final _amount = TextEditingController(
    text: widget.edit == null ? '' : _fmt(widget.edit!.recordMoneyValue),
  );
  late final _note = TextEditingController(text: widget.edit?.note ?? '');
  late BillCategory _cat = widget.edit?.category ??
      (widget.startSplit ? BillCategory.electricity : BillCategory.rent);
  late DateTime? _due = widget.edit?.dueDate;
  late int? _color = widget.edit?.colorValue;
  late _Mode _mode = widget.startSplit ? _Mode.split : _Mode.each;
  late final Set<String> _targets = {
    if (widget.presetUserId != null) widget.presetUserId!,
  };
  final Map<String, TextEditingController> _custom = {};
  late bool _asExpense = widget.startSplit;
  bool _notify = true;
  /// Split: everyone pays a whole number; the leftover fractions go to the
  /// apartment's expenses (ledger).
  bool _roundWhole = true;
  bool _busy = false;
  bool _prefilled = false;
  String? _error;

  static String _fmt(double v) => v % 1 == 0 ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

  List<AppUser> get _residents => widget.data.billable;

  @override
  void initState() {
    super.initState();
    if (widget.edit == null && widget.presetUserId == null) {
      _targets.addAll(_residents.map((r) => r.id));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _note.dispose();
    for (final c in _custom.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctrlFor(String uid) =>
      _custom.putIfAbsent(uid, () => TextEditingController(text: _amount.text));

  Map<String, double> _amounts() {
    final ids = _residents.where((r) => _targets.contains(r.id)).map((r) => r.id).toList();
    final total = Money.parse(_amount.text) ?? 0;
    switch (_mode) {
      case _Mode.each:
        return {for (final id in ids) id: total};
      case _Mode.split:
        if (ids.isEmpty) return const {};
        if (_roundWhole && !widget.credit) {
          final each = (total / ids.length).floorToDouble();
          return {for (final id in ids) id: each};
        }
        final parts = Money.split(total, ids.length);
        return {for (var i = 0; i < ids.length; i++) ids[i]: parts[i]};
      case _Mode.custom:
        return {for (final id in ids) id: Money.parse(_ctrlFor(id).text) ?? 0};
    }
  }

  /// What is left after the whole-number split (paid by the apartment).
  double get _remainder {
    if (_mode != _Mode.split || !_roundWhole || widget.credit) return 0;
    final total = Money.parse(_amount.text) ?? 0;
    final shared = _amounts().values.fold(0.0, (a, b) => a + b);
    final r = total - shared;
    return r > 0.009 ? double.parse(r.toStringAsFixed(2)) : 0;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final me = widget.data.me;
    const repo = BillsRepo();
    final restTitle = '${context.t('split_rest_title')} — ${_name.text.trim()}';
    final restNote = context.tf('split_rest_note', {'total': _amount.text, 'n': _targets.length});
    try {
      if (widget.edit != null) {
        await repo.update(
          actor: me,
          item: widget.edit!,
          credit: widget.credit,
          fields: {
            'recordName': _name.text.trim(),
            'recordMoneyValue': Money.parse(_amount.text)!,
            'category': _cat.key,
            'dueDate': _due == null ? null : Timestamp.fromDate(_due!),
            'note': _note.text.trim(),
            'colorValue': _color,
          },
        );
      } else {
        final amounts = _amounts()..removeWhere((k, v) => v <= 0);
        if (amounts.isEmpty) {
          setState(() {
            _busy = false;
            _error = context.t('err_pick_targets');
          });
          return;
        }
        await repo.addToMany(
          actor: me,
          apartmentId: widget.data.apt.id,
          amounts: amounts,
          credit: widget.credit,
          notify: _notify,
          draft: BillDraft(
            recordName: _name.text,
            amount: 0,
            category: _cat,
            dueDate: _due,
            note: _note.text,
            colorValue: _color,
            month: Dates.ym(_due ?? DateTime.now()),
          ),
        );
        final rest = _remainder;
        if (rest > 0) {
          await const LedgerRepo().add(widget.data.apt.id, me, {
            'type': 'expense',
            'title': restTitle,
            'amount': rest,
            'category': 'rounding',
            'date': Timestamp.now(),
            'note': restNote,
          });
        }
        if (_asExpense) {
          final total = amounts.values.fold(0.0, (a, b) => a + b);
          await const LedgerRepo().add(widget.data.apt.id, me, {
            'type': 'expense',
            'title': _name.text.trim(),
            'amount': _mode == _Mode.split ? (Money.parse(_amount.text) ?? total) : total,
            'category': _cat.key,
            'date': Timestamp.now(),
            'note': _note.text.trim(),
          });
        }
      }
      if (!mounted) return;
      final m = ScaffoldMessenger.of(context);
      final text = context.t('saved');
      Navigator.of(context).pop();
      m.showSnackBar(SnackBar(content: Text(text)));
    } catch (e) {
      setState(() => _error = context.t('err_generic'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final creating = widget.edit == null;
    if (creating && !_prefilled && _name.text.isEmpty) {
      _name.text = Labels.category(context, _cat);
    }
    _prefilled = true;
    final amounts = creating ? _amounts() : const <String, double>{};
    final total = amounts.values.fold(0.0, (a, b) => a + b);

    return Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Constrained(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.t('category'), style: const TextStyle(fontWeight: FontWeight.w700)),
                const Gap(8),
                ChoiceRow<BillCategory>(
                  values: BillCategory.values,
                  selected: _cat,
                  label: (c) => Labels.category(context, c),
                  icon: Labels.categoryIcon,
                  onChanged: (c) => setState(() {
                    _cat = c;
                    if (_name.text.trim().isEmpty ||
                        BillCategory.values.any((x) => Labels.category(context, x) == _name.text.trim())) {
                      _name.text = Labels.category(context, c);
                    }
                  }),
                ),
                const Gap(16),
                TextFormField(
                  controller: _name,
                  decoration: InputDecoration(
                    labelText: context.t('item_name'),
                    prefixIcon: const Icon(Icons.short_text_rounded),
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty) ? context.t('v_required') : null,
                ),
                const Gap(12),
                AmountField(
                  controller: _amount,
                  label: creating && _mode == _Mode.split ? context.t('total_amount') : context.t('amount'),
                  allowZero: creating && _mode == _Mode.custom,
                  onChanged: (_) => setState(() {}),
                ),
                const Gap(12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.event_rounded),
                        label: Text(_due == null ? context.t('due_date') : Dates.day(_due)),
                        onPressed: () async {
                          final now = DateTime.now();
                          final d = await showDatePicker(
                            context: context,
                            firstDate: DateTime(now.year - 3),
                            lastDate: DateTime(now.year + 3),
                            initialDate: _due ?? now,
                          );
                          if (d != null) setState(() => _due = d);
                        },
                      ),
                    ),
                    const Gap(8),
                    OutlinedButton.icon(
                      icon: Icon(Icons.circle, color: _color == null ? cs.outline : Color(_color!)),
                      label: Text(context.t('color')),
                      onPressed: () async {
                        final c = await pickItemColor(context, current: _color);
                        if (c != null) setState(() => _color = c == -1 ? null : c);
                      },
                    ),
                  ],
                ),
                const Gap(12),
                TextFormField(
                  controller: _note,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: context.t('note_optional'),
                    prefixIcon: const Icon(Icons.notes_rounded),
                  ),
                ),
                if (creating) ...[
                  SectionTitle(
                    context.t('who_pays'),
                    trailing: TextButton(
                      onPressed: () => setState(() {
                        if (_targets.length == _residents.length) {
                          _targets.clear();
                        } else {
                          _targets.addAll(_residents.map((r) => r.id));
                        }
                      }),
                      child: Text(context.t(
                        _targets.length == _residents.length ? 'unselect_all' : 'select_all',
                      )),
                    ),
                  ),
                  if (!widget.credit)
                    ChoiceRow<_Mode>(
                      values: _Mode.values,
                      selected: _mode,
                      label: (m) => context.t('mode_${m.name}'),
                      onChanged: (m) => setState(() => _mode = m),
                    ),
                  if (_mode == _Mode.split && !widget.credit) ...[
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _roundWhole,
                      onChanged: (v) => setState(() => _roundWhole = v),
                      title: Text(context.t('split_whole')),
                      subtitle: Text(_remainder > 0
                          ? context.tf('split_rest_hint', {'rest': Money.format(_remainder)})
                          : context.t('split_whole_hint')),
                    ),
                  ],
                  const Gap(8),
                  if (_residents.isEmpty)
                    EmptyState(icon: Icons.group_off_rounded, title: context.t('no_residents')),
                  for (final r in _residents)
                    Card(
                      margin: const EdgeInsets.only(bottom: 6),
                      child: CheckboxListTile(
                        value: _targets.contains(r.id),
                        onChanged: (v) => setState(() {
                          if (v == true) {
                            _targets.add(r.id);
                          } else {
                            _targets.remove(r.id);
                          }
                        }),
                        secondary: Avatar(text: r.initials, color: r.avatarColor, userId: r.id, photoRev: r.photoRev, size: 36),
                        title: Text(r.displayName),
                        subtitle: _mode == _Mode.custom && _targets.contains(r.id)
                            ? Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: TextField(
                                  controller: _ctrlFor(r.id),
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  textDirection: TextDirection.ltr,
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(isDense: true, suffixText: 'ج.م'),
                                ),
                              )
                            : (_targets.contains(r.id)
                                ? Text(Money.format(amounts[r.id] ?? 0), textDirection: TextDirection.ltr)
                                : null),
                      ),
                    ),
                  const Gap(8),
                  if (!widget.credit)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _asExpense,
                      onChanged: (v) => setState(() => _asExpense = v),
                      title: Text(context.t('also_expense')),
                      subtitle: Text(context.t('also_expense_hint')),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _notify,
                    onChanged: (v) => setState(() => _notify = v),
                    title: Text(context.t('notify_people')),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      context.tf('total_for_n', {'n': amounts.length, 'total': Money.format(total)}),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
                const Gap(12),
                FormErrorBanner(_error),
                FilledButton.icon(
                  icon: const Icon(Icons.check_rounded),
                  onPressed: _busy ? null : _save,
                  label: Text(context.t('save')),
                ),
                if (_color != null && creating) ...[
                  const Gap(8),
                  Center(
                    child: Text(
                      context.t('color_hint'),
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
