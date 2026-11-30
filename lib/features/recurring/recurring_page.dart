import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/app_user.dart';
import '../../core/models/bill_item.dart';
import '../../core/models/recurring_template.dart';
import '../../core/services/recurring_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../common/apt_loader.dart';

/// Fixed monthly lines: rent, internet, ... posted to each resident.
class RecurringPage extends StatelessWidget {
  final String aptId;
  const RecurringPage({super.key, required this.aptId});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t('recurring')), actions: const [ShotButton()]),
    body: AptLoader(
      aptId: aptId,
      requirePerm: AppPerm.bills,
      builder: (context, d) => _List(data: d),
    ),
  );
}

class _List extends StatefulWidget {
  final AptData data;
  const _List({required this.data});

  @override
  State<_List> createState() => _ListState();
}

class _ListState extends State<_List> {
  static const _svc = RecurringService();
  late final _stream = _svc.watch(widget.data.apt.id);

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add_recurring',
        icon: const Icon(Icons.add_rounded),
        label: Text(context.t('add_recurring')),
        onPressed: () => showRecurringEditor(context, d),
      ),
      body: StreamView<List<RecurringTemplate>>(
        stream: _stream,
        builder: (context, list) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Constrained(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Card(
                      color: cs.secondaryContainer.withValues(alpha: 0.5),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text(context.t('recurring_explain')),
                      ),
                    ),
                    const Gap(10),
                    if (list.isEmpty)
                      EmptyState(icon: Icons.event_repeat_rounded, title: context.t('no_recurring')),
                    for (final t in list)
                      ItemActions(
                        shotName: 'recurring',
                        copyText: () => [
                          '${Labels.category(context, t.category)}: ${t.recordName}',
                          '${context.t('amount')}: ${Money.format(t.recordMoneyValue)}',
                          '${context.t('day_of_month')}: ${t.dayOfMonth}',
                        ].join('\n'),
                        onEdit: () => showRecurringEditor(context, d, edit: t),
                        child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: (t.colorValue != null
                                      ? Color(t.colorValue!)
                                      : ItemPalette.forKey(t.category.key))
                                  .withValues(alpha: t.isActive ? 1 : 0.35),
                              foregroundColor: Colors.white,
                              child: Icon(Labels.categoryIcon(t.category)),
                            ),
                            title: Text(t.recordName, style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text([
                              t.splitMode == SplitMode.splitTotal
                                  ? '${context.t('mode_split')}: ${Money.format(t.recordMoneyValue)}'
                                  : '${context.t('mode_each')}: ${Money.format(t.recordMoneyValue)}',
                              context.tf('every_day_n', {'n': t.dayOfMonth}),
                              t.applyToAllUsers
                                  ? context.t('all_residents')
                                  : context.tf('n_residents', {'n': t.specificUserIds.length}),
                              if (t.lastRunMonth != null) '${context.t('last_run')}: ${t.lastRunMonth}',
                            ].join(' · ')),
                            isThreeLine: true,
                            trailing: Switch(
                              value: t.isActive,
                              onChanged: (v) => _svc.setActive(d.me, t, v),
                            ),
                            onTap: () => showRecurringEditor(context, d, edit: t),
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

Future<void> showRecurringEditor(BuildContext context, AptData d, {RecurringTemplate? edit}) =>
    showAppSheet<void>(context, _Editor(data: d, edit: edit));

class _Editor extends StatefulWidget {
  final AptData data;
  final RecurringTemplate? edit;
  const _Editor({required this.data, this.edit});

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final _form = GlobalKey<FormState>();
  late final e = widget.edit;
  late final _name = TextEditingController(text: e?.recordName ?? '');
  late final _amount = TextEditingController(
    text: e == null ? '' : e!.recordMoneyValue.toStringAsFixed(e!.recordMoneyValue % 1 == 0 ? 0 : 2),
  );
  late BillCategory _cat = e?.category ?? BillCategory.rent;
  late int _day = e?.dayOfMonth ?? widget.data.apt.dueDay;
  late String _mode = e?.splitMode ?? SplitMode.each;
  late bool _all = e?.applyToAllUsers ?? true;
  late final Set<String> _ids = {...?e?.specificUserIds};
  late final Map<String, TextEditingController> _per = {
    for (final r in widget.data.billable)
      r.id: TextEditingController(
        text: (e?.perUserAmounts[r.id] ?? 0) > 0 ? e!.perUserAmounts[r.id]!.toStringAsFixed(0) : '',
      ),
  };
  late int? _color = e?.colorValue;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    for (final c in _per.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (!_all && _ids.isEmpty) {
      showSnack(context, context.t('err_pick_targets'), error: true);
      return;
    }
    setState(() => _busy = true);
    final per = <String, double>{};
    _per.forEach((k, c) {
      final v = Money.parse(c.text);
      if (v != null && v > 0) per[k] = v;
    });
    await const RecurringService().save(
      actor: widget.data.me,
      apartmentId: widget.data.apt.id,
      id: e?.id,
      recordName: _name.text,
      amount: Money.parse(_amount.text)!,
      category: _cat,
      dayOfMonth: _day,
      splitMode: _mode,
      applyToAll: _all,
      specificUserIds: _ids.toList(),
      perUserAmounts: per,
      colorValue: _color,
      isActive: e?.isActive ?? true,
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final cs = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t(e == null ? 'add_recurring' : 'edit_recurring'),
                style: Theme.of(context).textTheme.titleLarge),
            const Gap(12),
            ChoiceRow<BillCategory>(
              values: BillCategory.values,
              selected: _cat,
              label: (c) => Labels.category(context, c),
              icon: Labels.categoryIcon,
              onChanged: (c) => setState(() {
                _cat = c;
                if (_name.text.trim().isEmpty) _name.text = Labels.category(context, c);
              }),
            ),
            const Gap(12),
            TextFormField(
              controller: _name,
              decoration: InputDecoration(labelText: context.t('item_name')),
              validator: (v) => (v == null || v.trim().isEmpty) ? context.t('v_required') : null,
            ),
            const Gap(10),
            AmountField(
              controller: _amount,
              label: _mode == SplitMode.splitTotal ? context.t('total_amount') : context.t('amount_each'),
            ),
            const Gap(10),
            ChoiceRow<String>(
              values: const [SplitMode.each, SplitMode.splitTotal],
              selected: _mode,
              label: (m) => context.t(m == SplitMode.each ? 'mode_each' : 'mode_split'),
              onChanged: (m) => setState(() => _mode = m),
            ),
            const Gap(10),
            Row(
              children: [
                Text(context.t('day_of_month')),
                Expanded(
                  child: Slider(
                    value: _day.toDouble(),
                    min: 1,
                    max: 28,
                    divisions: 27,
                    label: '$_day',
                    onChanged: (v) => setState(() => _day = v.round()),
                  ),
                ),
                Text('$_day', style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
            Row(
              children: [
                Text(context.t('color')),
                const Gap(8),
                InkWell(
                  onTap: () async {
                    final c = await pickItemColor(context, current: _color);
                    if (c != null) setState(() => _color = c == -1 ? null : c);
                  },
                  child: CircleAvatar(
                    radius: 14,
                    backgroundColor: _color == null ? cs.outlineVariant : Color(_color!),
                  ),
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _all,
              onChanged: (v) => setState(() => _all = v),
              title: Text(context.t('all_residents')),
            ),
            if (!_all)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.tf('n_residents', {'n': _ids.length}),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      if (_ids.length == d.billable.length) {
                        _ids.clear();
                      } else {
                        _ids.addAll(d.billable.map((r) => r.id));
                      }
                    }),
                    child: Text(context.t(
                      _ids.length == d.billable.length ? 'unselect_all' : 'select_all',
                    )),
                  ),
                ],
              ),
            Text(context.t('per_user_hint'), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            const Gap(6),
            for (final r in d.billable)
              Row(
                children: [
                  if (!_all)
                    Checkbox(
                      value: _ids.contains(r.id),
                      onChanged: (v) => setState(() => v == true ? _ids.add(r.id) : _ids.remove(r.id)),
                    ),
                  Expanded(child: Text(r.displayName)),
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _per[r.id],
                      enabled: _all || _ids.contains(r.id),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(isDense: true, hintText: context.t('default')),
                    ),
                  ),
                ],
              ),
            const Gap(16),
            FilledButton(onPressed: _busy ? null : _save, child: Text(context.t('save'))),
            if (e != null) ...[
              const Gap(8),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: cs.error),
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text(context.t('delete')),
                onPressed: () async {
                  final ok = await confirm(context,
                      title: context.t('delete_recurring_q'), danger: true, okText: context.t('delete'));
                  if (!ok) return;
                  await const RecurringService().delete(d.me, e!);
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
