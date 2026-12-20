import 'package:flutter/material.dart';

import '../../core/building/building_math.dart';
import '../../core/firebase/refs.dart';
import '../../core/l10n/l10n.dart';
import '../../core/models/building_admin.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/launch.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/ui.dart';
import 'admin_common.dart';

// ======================= upkeep =======================

/// Ready-made upkeep jobs: (string key, every N days).
const maintPresets = [
  ('ba_p_elevator', 30),
  ('ba_p_tank', 180),
  ('ba_p_pump', 90),
  ('ba_p_extinguisher', 365),
  ('ba_p_gas', 365),
  ('ba_p_stairs_paint', 730),
  ('ba_p_roof', 365),
  ('ba_p_sewage', 180),
];

class MaintTab extends StatelessWidget {
  final AdminData d;
  const MaintTab({super.key, required this.d});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add_maint',
        icon: const Icon(Icons.add_task_rounded),
        label: Text(context.t('ba_add_maint')),
        onPressed: () => showAppSheet<void>(context, _MaintEditor(d: d), scroll: true),
      ),
      body: d.maint.isEmpty
          ? EmptyState(icon: Icons.build_circle_rounded, title: context.t('ba_no_maint'), message: context.t('ba_maint_hint'))
          : Constrained(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
                children: [
                  for (final t in d.maint)
                    Card(
                      child: ListTile(
                        leading: Icon(Icons.build_circle_rounded, color: dueColor(context, t.daysLeft(now))),
                        title: Text(t.title),
                        subtitle: Text([
                          '${context.t('ba_next')}: ${Dates.day(t.nextDue)}',
                          context.tf('ba_every_days', {'n': t.everyDays}),
                          if (t.vendorName.isNotEmpty) t.vendorName,
                        ].join(' • ')),
                        trailing: FilledButton.tonal(
                          onPressed: () => showAppSheet<void>(context, _DoneSheet(d: d, task: t), scroll: true),
                          child: Text(context.t('ba_done')),
                        ),
                        onTap: () => showAppSheet<void>(context, _MaintEditor(d: d, edit: t), scroll: true),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

class _MaintEditor extends StatefulWidget {
  final AdminData d;
  final MaintTask? edit;
  const _MaintEditor({required this.d, this.edit});

  @override
  State<_MaintEditor> createState() => _MaintEditorState();
}

class _MaintEditorState extends State<_MaintEditor> {
  late final e = widget.edit;
  late final _title = TextEditingController(text: e?.title ?? '');
  late final _every = TextEditingController(text: '${e?.everyDays ?? 30}');
  late final _vendor = TextEditingController(text: e?.vendorName ?? '');
  late final _vendorPhone = TextEditingController(text: e?.vendorPhone ?? '');
  late final _notes = TextEditingController(text: e?.notes ?? '');
  late DateTime _next = e?.nextDue ?? BMath.addDays(DateTime.now(), 30);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(context.t(e == null ? 'ba_add_maint' : 'ba_edit_maint'), style: Theme.of(context).textTheme.titleLarge),
        const Gap(12),
        if (e == null) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final p in maintPresets)
                ActionChip(
                  label: Text(context.t(p.$1)),
                  onPressed: () => setState(() {
                    _title.text = context.t(p.$1);
                    _every.text = '${p.$2}';
                    _next = BMath.addDays(DateTime.now(), p.$2);
                  }),
                ),
            ],
          ),
          const Gap(12),
        ],
        baField(_title, context.t('title'), icon: Icons.build_rounded),
        baNumField(_every, context.t('ba_every'), suffix: context.t('ba_days')),
        DateButton(label: context.t('ba_next'), value: _next, onChanged: (v) => setState(() => _next = v)),
        baField(_vendor, context.t('ba_vendor'), icon: Icons.handyman_rounded),
        baField(_vendorPhone, context.t('phone'), icon: Icons.phone_rounded, type: TextInputType.phone),
        baField(_notes, context.t('ba_notes'), maxLines: 2),
        FilledButton.icon(
          icon: const Icon(Icons.save_rounded),
          label: Text(context.t('save')),
          onPressed: () async {
            if (_title.text.trim().isEmpty) return;
            await widget.d.repo.saveMaint(MaintTask(
              id: e?.id ?? '',
              title: _title.text,
              everyDays: (int.tryParse(_every.text.trim()) ?? 30).clamp(1, 3650),
              lastDone: e?.lastDone,
              nextDue: _next,
              vendorName: _vendor.text,
              vendorPhone: _vendorPhone.text,
              lastCost: e?.lastCost ?? 0,
              notes: _notes.text,
              history: e?.history ?? const [],
            ));
            if (context.mounted) Navigator.pop(context);
          },
        ),
        if (e != null) ...[
          if (e!.vendorPhone.isNotEmpty)
            OutlinedButton.icon(
              icon: const Icon(Icons.call_rounded),
              label: Text('${context.t('call')} ${e!.vendorName}'),
              onPressed: () => Launch.call(e!.vendorPhone),
            ),
          if (e!.history.isNotEmpty) ...[
            const Gap(12),
            SectionTitle(context.t('ba_history')),
            for (final h in e!.history.reversed)
              ListTile(
                dense: true,
                leading: const Icon(Icons.history_rounded),
                title: Text(Dates.day(F.date(h['date']))),
                subtitle: F.str(h['note']).isEmpty ? null : Text(F.str(h['note'])),
                trailing: MoneyText(F.dbl(h['cost'])),
              ),
          ],
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            icon: const Icon(Icons.delete_rounded),
            label: Text(context.t('delete')),
            onPressed: () async {
              if (!await confirm(context, title: context.t('ba_delete_maint_q'), danger: true)) return;
              await widget.d.repo.deleteMaint(e!.id);
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ],
      ],
    ),
  );
}

class _DoneSheet extends StatefulWidget {
  final AdminData d;
  final MaintTask task;
  const _DoneSheet({required this.d, required this.task});

  @override
  State<_DoneSheet> createState() => _DoneSheetState();
}

class _DoneSheetState extends State<_DoneSheet> {
  late final _cost = TextEditingController(text: numText(widget.task.lastCost));
  final _note = TextEditingController();
  DateTime _date = DateTime.now();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('${context.t('ba_done')}: ${widget.task.title}', style: Theme.of(context).textTheme.titleLarge),
        const Gap(12),
        DateButton(label: context.t('date'), value: _date, onChanged: (v) => setState(() => _date = v)),
        AmountField(controller: _cost, label: context.t('ba_cost'), allowZero: true),
        Padding(
          padding: const EdgeInsets.all(4),
          child: Text(context.t('ba_cost_hint'), style: Theme.of(context).textTheme.bodySmall),
        ),
        baField(_note, context.t('ba_notes')),
        Text(context.tf('ba_next_will_be', {'date': Dates.day(BMath.addDays(_date, widget.task.everyDays))})),
        const Gap(12),
        FilledButton.icon(
          icon: const Icon(Icons.done_all_rounded),
          label: Text(context.t('save')),
          onPressed: () async {
            await widget.d.repo.maintDone(widget.task, _date, numOf(_cost), _note.text);
            if (context.mounted) Navigator.pop(context);
          },
        ),
      ],
    ),
  );
}

// ======================= staff =======================

double _paidIn(StaffMember s, String kind, DateTime month) => s.payments
    .where((p) => F.str(p['kind']) == kind && BMath.monthKey(F.date(p['date']) ?? DateTime(2000)) == BMath.monthKey(month))
    .fold(0.0, (a, p) => a + F.dbl(p['amount']));

class StaffTab extends StatelessWidget {
  final AdminData d;
  const StaffTab({super.key, required this.d});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add_staff',
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: Text(context.t('ba_add_staff')),
        onPressed: () => showAppSheet<void>(context, _StaffEditor(d: d), scroll: true),
      ),
      body: d.staff.isEmpty
          ? EmptyState(icon: Icons.engineering_rounded, title: context.t('ba_no_staff'), message: context.t('ba_staff_hint'))
          : Constrained(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
                children: [
                  for (final s in d.staff)
                    Builder(builder: (context) {
                      final salary = _paidIn(s, 'salary', now);
                      final adv = _paidIn(s, 'advance', now);
                      final done = salary + adv >= s.salary && s.salary > 0;
                      return Card(
                        child: ListTile(
                          leading: Avatar(text: s.name, color: s.active ? null : 0xFF9E9E9E),
                          title: Text(s.name),
                          subtitle: Text([
                            if (s.job.isNotEmpty) s.job,
                            '${context.t('ba_salary')} ${Money.format(s.salary)}',
                            if (adv > 0) '${context.t('ba_advances')} ${Money.format(adv)}',
                          ].join(' • ')),
                          trailing: Pill(
                            context.t(done ? 'ba_salary_paid' : 'ba_salary_due'),
                            color: done ? const Color(0xFF2E7D6B) : const Color(0xFFC77700),
                          ),
                          onTap: () => showAppSheet<void>(context, _StaffSheet(d: d, staff: s), scroll: true),
                        ),
                      );
                    }),
                ],
              ),
            ),
    );
  }
}

class _StaffSheet extends StatelessWidget {
  final AdminData d;
  final StaffMember staff;
  const _StaffSheet({required this.d, required this.staff});

  @override
  Widget build(BuildContext context) {
    final s = staff;
    final now = DateTime.now();
    final adv = _paidIn(s, 'advance', now);
    final salary = _paidIn(s, 'salary', now);
    final left = (s.salary - adv - salary).clamp(0, double.infinity).toDouble();
    final pays = [...s.payments]..sort((a, b) => (F.date(b['date']) ?? DateTime(2000)).compareTo(F.date(a['date']) ?? DateTime(2000)));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(s.name, style: Theme.of(context).textTheme.titleLarge),
          if (s.job.isNotEmpty) Text(s.job),
          const Gap(8),
          StatGrid(children: [
            StatTile(label: context.t('ba_salary'), value: Money.format(s.salary), icon: Icons.payments_rounded),
            StatTile(label: context.t('ba_advances_month'), value: Money.format(adv), icon: Icons.money_off_rounded),
            StatTile(label: context.t('ba_salary_left'), value: Money.format(left), icon: Icons.account_balance_wallet_rounded),
          ]),
          const Gap(12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                icon: const Icon(Icons.payments_rounded),
                label: Text(context.t('ba_pay_salary')),
                onPressed: () => _pay(context, 'salary', left),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.money_off_rounded),
                label: Text(context.t('ba_give_advance')),
                onPressed: () => _pay(context, 'advance', 0),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.card_giftcard_rounded),
                label: Text(context.t('ba_give_bonus')),
                onPressed: () => _pay(context, 'bonus', 0),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.beach_access_rounded),
                label: Text(context.t('ba_add_leave')),
                onPressed: () => _leave(context),
              ),
              if (s.phone.isNotEmpty)
                OutlinedButton.icon(icon: const Icon(Icons.call_rounded), label: Text(context.t('call')), onPressed: () => Launch.call(s.phone)),
              TextButton.icon(
                icon: const Icon(Icons.edit_rounded),
                label: Text(context.t('edit')),
                onPressed: () {
                  Navigator.pop(context);
                  showAppSheet<void>(context, _StaffEditor(d: d, edit: s), scroll: true);
                },
              ),
            ],
          ),
          if (s.leaves.isNotEmpty) ...[
            const Gap(12),
            SectionTitle(context.t('ba_leaves')),
            for (final l in s.leaves.reversed.take(10))
              ListTile(
                dense: true,
                leading: const Icon(Icons.beach_access_rounded),
                title: Text('${Dates.day(F.date(l['from']))} → ${Dates.day(F.date(l['to']))}'),
                subtitle: F.str(l['note']).isEmpty ? null : Text(F.str(l['note'])),
              ),
          ],
          if (pays.isNotEmpty) ...[
            const Gap(12),
            SectionTitle(context.t('ba_history')),
            for (final p in pays.take(24))
              ListTile(
                dense: true,
                leading: const Icon(Icons.receipt_rounded),
                title: Text('${context.t('ba_pay_${F.str(p['kind'], 'salary')}')} • ${Dates.day(F.date(p['date']))}'),
                subtitle: F.str(p['note']).isEmpty ? null : Text(F.str(p['note'])),
                trailing: MoneyText(F.dbl(p['amount'])),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _pay(BuildContext context, String kind, double suggested) async {
    final amount = TextEditingController(text: numText(suggested));
    final note = TextEditingController();
    final nav = Navigator.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${context.t('ba_pay_$kind')} — ${staff.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AmountField(controller: amount, label: context.t('amount')),
            const Gap(8),
            TextField(controller: note, decoration: InputDecoration(labelText: context.t('ba_notes'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(context.t('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(context.t('save'))),
        ],
      ),
    );
    final a = numOf(amount);
    if (ok != true || a <= 0 || !context.mounted) return;
    await d.repo.payStaff(staff, a, kind, DateTime.now(), note.text, costTitle: '${context.t('ba_pay_$kind')} — ${staff.name}');
    nav.pop();
  }

  Future<void> _leave(BuildContext context) async {
    final range = await showDateRangePicker(context: context, firstDate: DateTime(2015), lastDate: DateTime(2100));
    if (range == null || !context.mounted) return;
    final note = await promptText(context, title: context.t('ba_add_leave'), label: context.t('ba_notes'));
    await d.repo.addLeave(staff, range.start, range.end, note ?? '');
    if (context.mounted) Navigator.pop(context);
  }
}

class _StaffEditor extends StatefulWidget {
  final AdminData d;
  final StaffMember? edit;
  const _StaffEditor({required this.d, this.edit});

  @override
  State<_StaffEditor> createState() => _StaffEditorState();
}

class _StaffEditorState extends State<_StaffEditor> {
  late final e = widget.edit;
  late final _name = TextEditingController(text: e?.name ?? '');
  late final _phone = TextEditingController(text: e?.phone ?? '');
  late final _job = TextEditingController(text: e?.job ?? '');
  late final _salary = TextEditingController(text: numText(e?.salary ?? 0));
  late final _payDay = TextEditingController(text: '${e?.payDay ?? 1}');
  late bool _active = e?.active ?? true;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(context.t(e == null ? 'ba_add_staff' : 'ba_edit_staff'), style: Theme.of(context).textTheme.titleLarge),
        const Gap(12),
        baField(_name, context.t('ba_staff_name'), icon: Icons.person_rounded),
        baField(_phone, context.t('phone'), icon: Icons.phone_rounded, type: TextInputType.phone),
        Wrap(
          spacing: 6,
          children: [
            for (final j in const ['ba_j_bawab', 'ba_j_cleaner', 'ba_j_guard', 'ba_j_gardener'])
              ActionChip(label: Text(context.t(j)), onPressed: () => setState(() => _job.text = context.t(j))),
          ],
        ),
        const Gap(8),
        baField(_job, context.t('ba_job'), icon: Icons.work_rounded),
        Row(children: [
          Expanded(child: baNumField(_salary, context.t('ba_salary'), suffix: 'ج.م')),
          const Gap(8),
          SizedBox(width: 110, child: baNumField(_payDay, context.t('ba_pay_day'))),
        ]),
        if (e != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(context.t('ba_staff_active')),
            value: _active,
            onChanged: (v) => setState(() => _active = v),
          ),
        FilledButton.icon(
          icon: const Icon(Icons.save_rounded),
          label: Text(context.t('save')),
          onPressed: () async {
            if (_name.text.trim().isEmpty) return;
            await widget.d.repo.saveStaff(StaffMember(
              id: e?.id ?? '',
              name: _name.text,
              phone: _phone.text,
              job: _job.text,
              salary: numOf(_salary),
              payDay: (int.tryParse(_payDay.text.trim()) ?? 1).clamp(1, 28),
              active: _active,
              payments: e?.payments ?? const [],
              leaves: e?.leaves ?? const [],
            ));
            if (context.mounted) Navigator.pop(context);
          },
        ),
        if (e != null)
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            icon: const Icon(Icons.delete_rounded),
            label: Text(context.t('delete')),
            onPressed: () async {
              if (!await confirm(context, title: context.t('ba_delete_staff_q'), danger: true)) return;
              await widget.d.repo.deleteStaff(e!.id);
              if (context.mounted) Navigator.pop(context);
            },
          ),
      ],
    ),
  );
}
