import 'package:flutter/material.dart';

import '../../core/building/building_math.dart';
import '../../core/l10n/l10n.dart';
import '../../core/models/building_admin.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/launch.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/ui.dart';
import '../common/user_picker.dart';
import 'admin_common.dart';

const _green = Color(0xFF2E7D6B);
const _orange = Color(0xFFC77700);
const payMethods = ['cash', 'instapay', 'wallet', 'bank'];
const costCategories = ['staff', 'electricity', 'water', 'cleaning', 'elevator', 'maintenance', 'other'];

// ======================= units =======================

class UnitsTab extends StatelessWidget {
  final AdminData d;
  const UnitsTab({super.key, required this.d});

  @override
  Widget build(BuildContext context) {
    final apts = d.apartments!;
    if (apts.isEmpty) {
      return EmptyState(icon: Icons.door_front_door_rounded, title: context.t('ba_no_units'), message: context.t('ba_no_units_hint'));
    }
    final cs = Theme.of(context).colorScheme;
    return Constrained(
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text(context.t('ba_units_hint'), style: TextStyle(color: cs.onSurfaceVariant)),
          const Gap(8),
          for (final a in apts)
            Builder(builder: (context) {
              final u = d.unit(a.id);
              final lease = d.leaseOf(a.id);
              final occ = lease != null ? 'tenant' : u.occupancy;
              final color = switch (occ) { 'tenant' => _green, 'vacant' => _orange, _ => cs.primary };
              return Card(
                child: ListTile(
                  leading: Icon(Icons.door_front_door_rounded, color: color),
                  title: Text(a.name),
                  subtitle: Text([
                    if (u.area > 0) '${Money.format(u.area, withCurrency: false)} ${context.t('ba_m2')}',
                    if (u.share > 0) '${Money.format(u.share, withCurrency: false)}%',
                    if (u.ownerName.isNotEmpty) '${context.t('ba_owner')}: ${u.ownerName}',
                    if (lease != null) '${context.t('ba_tenant')}: ${lease.tenantName}',
                  ].join(' • ')),
                  trailing: Pill(context.t('ba_occ_$occ'), color: color),
                  onTap: () => showAppSheet<void>(context, _UnitEditor(d: d, unit: u, aptName: a.name), scroll: true),
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _UnitEditor extends StatefulWidget {
  final AdminData d;
  final UnitInfo unit;
  final String aptName;
  const _UnitEditor({required this.d, required this.unit, required this.aptName});

  @override
  State<_UnitEditor> createState() => _UnitEditorState();
}

class _UnitEditorState extends State<_UnitEditor> {
  late final u = widget.unit;
  late final _area = TextEditingController(text: numText(u.area));
  late final _share = TextEditingController(text: numText(u.share));
  late final _owner = TextEditingController(text: u.ownerName);
  late final _ownerPhone = TextEditingController(text: u.ownerPhone);
  late final _elec = TextEditingController(text: u.elecMeter);
  late final _water = TextEditingController(text: u.waterMeter);
  late final _gas = TextEditingController(text: u.gasMeter);
  late final _notes = TextEditingController(text: u.notes);
  late String _occ = u.occupancy;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.aptName, style: Theme.of(context).textTheme.titleLarge),
        const Gap(12),
        ChoiceRow<String>(
          values: const ['owner', 'tenant', 'vacant'],
          selected: _occ,
          label: (v) => context.t('ba_occ_$v'),
          onChanged: (v) => setState(() => _occ = v),
        ),
        const Gap(12),
        Row(children: [
          Expanded(child: baNumField(_area, context.t('ba_area'), suffix: context.t('ba_m2'))),
          const Gap(8),
          Expanded(child: baNumField(_share, context.t('ba_share'), suffix: '%')),
        ]),
        baField(_owner, context.t('ba_owner_name'), icon: Icons.person_rounded),
        baField(_ownerPhone, context.t('phone'), icon: Icons.phone_rounded, type: TextInputType.phone),
        baField(_elec, context.t('ba_meter_elec'), icon: Icons.bolt_rounded),
        baField(_water, context.t('ba_meter_water'), icon: Icons.water_drop_rounded),
        baField(_gas, context.t('ba_meter_gas'), icon: Icons.local_fire_department_rounded),
        baField(_notes, context.t('ba_notes'), icon: Icons.notes_rounded, maxLines: 3),
        FilledButton.icon(
          icon: const Icon(Icons.save_rounded),
          label: Text(context.t('save')),
          onPressed: () async {
            await widget.d.repo.saveUnit(UnitInfo(
              aptId: u.aptId,
              area: numOf(_area),
              share: numOf(_share),
              ownerName: _owner.text,
              ownerPhone: _ownerPhone.text,
              occupancy: _occ,
              elecMeter: _elec.text,
              waterMeter: _water.text,
              gasMeter: _gas.text,
              notes: _notes.text,
            ));
            if (context.mounted) Navigator.pop(context);
          },
        ),
      ],
    ),
  );
}

// ======================= rents =======================

class RentsTab extends StatefulWidget {
  final AdminData d;
  const RentsTab({super.key, required this.d});

  @override
  State<RentsTab> createState() => _RentsTabState();
}

class _RentsTabState extends State<RentsTab> {
  String _filter = 'unpaid';

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final now = DateTime.now();
    final leases = d.leases!;
    final bills = d.rents!.where((r) => switch (_filter) {
      'late' => r.isLate(now),
      'unpaid' => !r.isPaid,
      _ => true,
    }).toList();
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add_lease',
        icon: const Icon(Icons.note_add_rounded),
        label: Text(context.t('ba_new_lease')),
        onPressed: d.apartments!.isEmpty ? null : () => showLeaseEditor(context, d),
      ),
      body: Constrained(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
          children: [
            SectionTitle(context.t('ba_leases')),
            if (leases.isEmpty) Text(context.t('ba_no_leases')),
            for (final l in leases)
              Card(
                child: ListTile(
                  leading: Icon(Icons.assignment_rounded, color: l.active ? _green : Colors.grey),
                  title: Text('${l.aptName} — ${l.tenantName}'),
                  subtitle: Text(
                    '${Money.format(BMath.rentFor(l, now))} • ${Dates.day(l.start)} → ${Dates.day(l.end)}'
                    '${l.active ? '' : ' • ${context.t('ba_ended')}'}'
                    '${l.tenantUserId == null ? '' : ' • ${context.t('ba_linked')}'}',
                  ),
                  trailing: l.active ? Pill(daysLeftText(context, l.daysLeft(now)), color: dueColor(context, l.daysLeft(now) - 23)) : null,
                  onTap: () => showLeaseEditor(context, d, edit: l),
                ),
              ),
            const Gap(16),
            SectionTitle(context.t('ba_rent_months')),
            ChoiceRow<String>(
              values: const ['late', 'unpaid', 'all'],
              selected: _filter,
              label: (v) => context.t('ba_f_$v'),
              onChanged: (v) => setState(() => _filter = v),
            ),
            const Gap(8),
            if (bills.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(context.t('ba_no_rents'))),
            for (final r in bills)
              Card(
                child: ListTile(
                  leading: Icon(
                    r.isPaid ? Icons.check_circle_rounded : (r.isLate(now) ? Icons.error_rounded : Icons.schedule_rounded),
                    color: r.isPaid ? _green : (r.isLate(now) ? Theme.of(context).colorScheme.error : _orange),
                  ),
                  title: Text('${r.aptName} — ${Dates.monthLabel(r.month, ar: context.isAr)}'),
                  subtitle: Text('${r.tenantName} • ${context.t('ba_due')} ${Dates.day(r.due)}'),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      MoneyText(r.amount, style: const TextStyle(fontWeight: FontWeight.bold)),
                      if (!r.isPaid && r.paid > 0) Text('${context.t('ba_left')} ${Money.format(r.left)}', style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                  onTap: () => showAppSheet<void>(context, _RentSheet(d: d, bill: r), scroll: true),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> showLeaseEditor(BuildContext context, AdminData d, {Lease? edit}) =>
    showAppSheet<void>(context, _LeaseEditor(d: d, edit: edit), scroll: true);

class _LeaseEditor extends StatefulWidget {
  final AdminData d;
  final Lease? edit;
  const _LeaseEditor({required this.d, this.edit});

  @override
  State<_LeaseEditor> createState() => _LeaseEditorState();
}

class _LeaseEditorState extends State<_LeaseEditor> {
  late final e = widget.edit;
  late String _apt = e?.aptId ?? _firstFreeApt();
  late final _name = TextEditingController(text: e?.tenantName ?? '');
  late final _phone = TextEditingController(text: e?.tenantPhone ?? '');
  late final _rent = TextEditingController(text: numText(e?.rent ?? 0));
  late final _dueDay = TextEditingController(text: '${e?.dueDay ?? 1}');
  late final _inc = TextEditingController(text: numText(e?.increasePct ?? 10));
  late final _incEvery = TextEditingController(text: '${e?.increaseEvery ?? 12}');
  late final _deposit = TextEditingController(text: numText(e?.deposit ?? 0));
  late final _notes = TextEditingController(text: e?.notes ?? '');
  late DateTime _start = e?.start ?? DateTime(DateTime.now().year, DateTime.now().month);
  late DateTime _end = e?.end ?? DateTime(_start.year + 1, _start.month, _start.day - 1);
  late String? _tenantUserId = e?.tenantUserId;
  String _tenantUserName = '';
  late bool _active = e?.active ?? true;
  String? _error;

  String _firstFreeApt() {
    final apts = widget.d.apartments!;
    return apts.where((a) => widget.d.leaseOf(a.id) == null).map((a) => a.id).firstOrNull ?? apts.first.id;
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(context.t(e == null ? 'ba_new_lease' : 'ba_edit_lease'), style: Theme.of(context).textTheme.titleLarge),
        const Gap(12),
        if (_error != null) FormErrorBanner(_error!),
        DropdownButtonFormField<String>(
          initialValue: _apt,
          decoration: InputDecoration(labelText: context.t('apartment'), prefixIcon: const Icon(Icons.door_front_door_rounded)),
          items: [for (final a in widget.d.apartments!) DropdownMenuItem(value: a.id, child: Text(a.name))],
          onChanged: (v) => setState(() => _apt = v ?? _apt),
        ),
        const Gap(10),
        baField(_name, context.t('ba_tenant_name'), icon: Icons.person_rounded),
        baField(_phone, context.t('phone'), icon: Icons.phone_rounded, type: TextInputType.phone),
        OutlinedButton.icon(
          icon: Icon(_tenantUserId == null ? Icons.link_rounded : Icons.link_off_rounded),
          label: Text(_tenantUserId == null
              ? context.t('ba_link_tenant')
              : '${context.t('ba_linked')}${_tenantUserName.isEmpty ? '' : ': $_tenantUserName'} — ${context.t('ba_unlink')}'),
          onPressed: () async {
            if (_tenantUserId != null) {
              setState(() => _tenantUserId = null);
              return;
            }
            final u = await pickExistingUser(context, title: context.t('ba_link_tenant'));
            if (u != null) {
              setState(() {
                _tenantUserId = u.id;
                _tenantUserName = u.displayName;
                if (_name.text.trim().isEmpty) _name.text = u.displayName;
                if (_phone.text.trim().isEmpty) _phone.text = u.phoneNumber;
              });
            }
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
          child: Text(context.t('ba_link_hint'), style: Theme.of(context).textTheme.bodySmall),
        ),
        DateButton(label: context.t('ba_start'), value: _start, onChanged: (v) => setState(() => _start = v)),
        DateButton(label: context.t('ba_end'), value: _end, onChanged: (v) => setState(() => _end = v)),
        Row(children: [
          Expanded(child: baNumField(_rent, context.t('ba_monthly_rent'), suffix: 'ج.م')),
          const Gap(8),
          SizedBox(width: 110, child: baNumField(_dueDay, context.t('ba_due_day'))),
        ]),
        Row(children: [
          Expanded(child: baNumField(_inc, context.t('ba_increase_pct'), suffix: '%')),
          const Gap(8),
          Expanded(child: baNumField(_incEvery, context.t('ba_increase_every'), suffix: context.t('ba_months'))),
        ]),
        baNumField(_deposit, context.t('ba_deposit'), suffix: 'ج.م'),
        baField(_notes, context.t('ba_notes'), maxLines: 2),
        if (e != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(context.t('ba_lease_active')),
            value: _active,
            onChanged: (v) => setState(() => _active = v),
          ),
        const Gap(8),
        FilledButton.icon(icon: const Icon(Icons.save_rounded), label: Text(context.t('save')), onPressed: _save),
        if (e != null) ...[
          const Gap(8),
          if (e!.tenantPhone.isNotEmpty)
            OutlinedButton.icon(
              icon: const Icon(Icons.call_rounded),
              label: Text(context.t('call')),
              onPressed: () => Launch.call(e!.tenantPhone),
            ),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            icon: const Icon(Icons.delete_rounded),
            label: Text(context.t('delete')),
            onPressed: () async {
              final ok = await confirm(context, title: context.t('ba_delete_lease_q'), message: context.t('ba_delete_lease_msg'), danger: true);
              if (!ok) return;
              await widget.d.repo.deleteLease(e!);
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ],
      ],
    ),
  );

  Future<void> _save() async {
    final rent = numOf(_rent);
    if (_name.text.trim().isEmpty) {
      setState(() => _error = context.t('ba_err_tenant'));
      return;
    }
    if (rent <= 0) {
      setState(() => _error = context.t('ba_err_rent'));
      return;
    }
    if (!_end.isAfter(_start)) {
      setState(() => _error = context.t('ba_err_dates'));
      return;
    }
    final other = widget.d.leaseOf(_apt);
    if (other != null && other.id != e?.id && _active) {
      setState(() => _error = context.t('ba_err_apt_rented'));
      return;
    }
    final l = Lease(
      id: e?.id ?? '',
      aptId: _apt,
      aptName: widget.d.aptName(_apt),
      tenantName: _name.text,
      tenantPhone: _phone.text,
      tenantUserId: _tenantUserId,
      start: _start,
      end: _end,
      rent: rent,
      dueDay: (int.tryParse(_dueDay.text.trim()) ?? 1).clamp(1, 28),
      increasePct: numOf(_inc),
      increaseEvery: int.tryParse(_incEvery.text.trim()) ?? 12,
      deposit: numOf(_deposit),
      active: _active,
      notes: _notes.text,
    );
    final nav = Navigator.of(context);
    final id = await widget.d.repo.saveLease(l, oldTenantUserId: e?.tenantUserId);
    // create the bills that are due now (from the start month)
    final saved = Lease.fromMap(l.toMap(), id);
    await widget.d.repo.ensureRents([saved], widget.d.rents ?? const [], DateTime.now());
    nav.pop();
  }
}

class _RentSheet extends StatefulWidget {
  final AdminData d;
  final RentBill bill;
  const _RentSheet({required this.d, required this.bill});

  @override
  State<_RentSheet> createState() => _RentSheetState();
}

class _RentSheetState extends State<_RentSheet> {
  late final r = widget.bill;
  late final _amount = TextEditingController(text: numText(r.left));
  String _method = 'cash';

  Lease? get _lease => widget.d.leases!.where((l) => l.id == r.leaseId).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final phone = _lease?.tenantPhone ?? '';
    final month = Dates.monthLabel(r.month, ar: context.isAr);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('${r.aptName} — $month', style: Theme.of(context).textTheme.titleLarge),
          Text(r.tenantName),
          const Gap(8),
          StatGrid(children: [
            StatTile(label: context.t('ba_col_amount'), value: Money.format(r.amount), icon: Icons.key_rounded),
            StatTile(label: context.t('ba_col_paid'), value: Money.format(r.paid), icon: Icons.done_rounded, color: _green),
          ]),
          const Gap(12),
          if (!r.isPaid) ...[
            AmountField(controller: _amount, label: context.t('ba_pay_amount')),
            const Gap(8),
            ChoiceRow<String>(values: payMethods, selected: _method, label: (v) => context.t('ba_m_$v'), onChanged: (v) => setState(() => _method = v)),
            const Gap(12),
            FilledButton.icon(
              icon: const Icon(Icons.done_all_rounded),
              label: Text(context.t('ba_record_payment')),
              onPressed: () async {
                final a = numOf(_amount);
                if (a <= 0) return;
                await widget.d.repo.payRent(r, a, _method, DateTime.now());
                if (context.mounted) Navigator.pop(context);
              },
            ),
            if (phone.isNotEmpty) ...[
              const Gap(8),
              OutlinedButton.icon(
                icon: const Icon(Icons.chat_rounded),
                label: Text(context.t('ba_remind_whatsapp')),
                onPressed: () => Launch.whatsapp(
                  phone,
                  context.tf('ba_wa_rent_reminder', {'name': r.tenantName, 'month': month, 'amount': Money.format(r.left), 'apt': r.aptName}),
                ),
              ),
            ],
          ] else ...[
            OutlinedButton.icon(
              icon: const Icon(Icons.receipt_rounded),
              label: Text(context.t('ba_send_receipt')),
              onPressed: () {
                final text = context.tf('ba_wa_receipt', {
                  'name': r.tenantName,
                  'month': month,
                  'amount': Money.format(r.paid),
                  'apt': r.aptName,
                  'date': Dates.day(r.paidAt),
                });
                phone.isEmpty ? Launch.whatsappShare(text) : Launch.whatsapp(phone, text);
              },
            ),
            TextButton.icon(
              icon: const Icon(Icons.undo_rounded),
              label: Text(context.t('ba_mark_unpaid')),
              onPressed: () async {
                await widget.d.repo.resetRent(r);
                if (context.mounted) Navigator.pop(context);
              },
            ),
          ],
        ],
      ),
    );
  }
}

// ======================= shared costs & fees =======================

class CostsTab extends StatefulWidget {
  final AdminData d;
  const CostsTab({super.key, required this.d});

  @override
  State<CostsTab> createState() => _CostsTabState();
}

class _CostsTabState extends State<CostsTab> {
  DateTime _month = BMath.monthStart(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final key = BMath.monthKey(_month);
    final costs = d.expenses.where((e) => BMath.monthKey(e.date) == key).toList();
    final total = costs.fold(0.0, (s, e) => s + e.amount);
    final fees = d.fees[key];
    final month = Dates.monthLabel(_month, ar: context.isAr);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add_cost',
        icon: const Icon(Icons.add_rounded),
        label: Text(context.t('ba_add_cost')),
        onPressed: () => showAppSheet<void>(context, _CostEditor(d: d, month: _month), scroll: true),
      ),
      body: Constrained(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
          children: [
            MonthSwitcher(month: _month, onChanged: (m) => setState(() => _month = m)),
            SectionTitle(context.t('ba_costs'), trailing: MoneyText(total, style: const TextStyle(fontWeight: FontWeight.bold))),
            if (costs.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(context.t('ba_no_costs'))),
            for (final c in costs)
              Card(
                child: ListTile(
                  leading: Icon(_catIcon(c.category)),
                  title: Text(c.title),
                  subtitle: Text('${context.t('ba_cat_${c.category}')} • ${Dates.day(c.date)}${c.note.isEmpty ? '' : ' • ${c.note}'}'),
                  trailing: MoneyText(c.amount),
                  onTap: () => showAppSheet<void>(context, _CostEditor(d: d, month: _month, edit: c), scroll: true),
                ),
              ),
            const Gap(16),
            SectionTitle(
              context.t('ba_fees'),
              trailing: TextButton.icon(
                icon: const Icon(Icons.call_split_rounded),
                label: Text(context.t(fees == null ? 'ba_split_fees' : 'ba_resplit')),
                onPressed: d.apartments!.isEmpty
                    ? null
                    : () => showAppSheet<void>(context, _SplitSheet(d: d, month: key, suggested: total, old: fees), scroll: true),
              ),
            ),
            if (fees == null)
              Padding(padding: const EdgeInsets.all(8), child: Text(context.t('ba_fees_hint')))
            else ...[
              Text(
                '${context.t('ba_split_${fees.mode}')} • ${context.t('ba_total')} ${Money.format(fees.total)} • '
                '${context.t('ba_fees_collected')} ${Money.format(fees.collected)}',
              ),
              const Gap(6),
              for (final e in fees.items.entries)
                Card(
                  child: CheckboxListTile(
                    value: e.value.isPaid,
                    title: Text(e.value.aptName),
                    subtitle: Text(e.value.isPaid ? '${context.t('ba_paid_on')} ${Dates.day(e.value.paidAt)}' : context.t('ba_not_paid')),
                    secondary: MoneyText(e.value.amount),
                    onChanged: (v) => d.repo.payFee(fees, e.key, v ?? false),
                  ),
                ),
              const Gap(8),
              OutlinedButton.icon(
                icon: const Icon(Icons.campaign_rounded),
                label: Text(context.t('ba_fees_whatsapp')),
                onPressed: () => Launch.whatsappShare([
                  context.tf('ba_wa_fees_head', {'month': month}),
                  for (final e in fees.items.values) '• ${e.aptName}: ${Money.format(e.amount)} ${e.isPaid ? '✅' : '⏳'}',
                  '${context.t('ba_total')}: ${Money.format(fees.total)}',
                ].join('\n')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

IconData _catIcon(String c) => switch (c) {
  'staff' => Icons.engineering_rounded,
  'electricity' => Icons.bolt_rounded,
  'water' => Icons.water_drop_rounded,
  'cleaning' => Icons.cleaning_services_rounded,
  'elevator' => Icons.elevator_rounded,
  'maintenance' => Icons.build_rounded,
  _ => Icons.receipt_rounded,
};

class _CostEditor extends StatefulWidget {
  final AdminData d;
  final DateTime month;
  final CommonExpense? edit;
  const _CostEditor({required this.d, required this.month, this.edit});

  @override
  State<_CostEditor> createState() => _CostEditorState();
}

class _CostEditorState extends State<_CostEditor> {
  late final e = widget.edit;
  late final _title = TextEditingController(text: e?.title ?? '');
  late final _amount = TextEditingController(text: numText(e?.amount ?? 0));
  late final _note = TextEditingController(text: e?.note ?? '');
  late String _cat = e?.category ?? 'electricity';
  late DateTime _date = e?.date ??
      (BMath.monthKey(widget.month) == BMath.monthKey(DateTime.now()) ? DateTime.now() : widget.month);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(context.t(e == null ? 'ba_add_cost' : 'ba_edit_cost'), style: Theme.of(context).textTheme.titleLarge),
        const Gap(12),
        ChoiceRow<String>(
          values: costCategories,
          selected: _cat,
          label: (v) => context.t('ba_cat_$v'),
          icon: _catIcon,
          onChanged: (v) => setState(() {
            _cat = v;
            if (_title.text.trim().isEmpty) _title.text = context.t('ba_cat_$v');
          }),
        ),
        const Gap(12),
        baField(_title, context.t('title')),
        AmountField(controller: _amount, label: context.t('amount')),
        const Gap(10),
        DateButton(label: context.t('date'), value: _date, onChanged: (v) => setState(() => _date = v)),
        baField(_note, context.t('ba_notes')),
        FilledButton.icon(
          icon: const Icon(Icons.save_rounded),
          label: Text(context.t('save')),
          onPressed: () async {
            final a = numOf(_amount);
            if (a <= 0) return;
            await widget.d.repo.saveExpense(CommonExpense(
              id: e?.id ?? '',
              title: _title.text.trim().isEmpty ? context.t('ba_cat_$_cat') : _title.text,
              category: _cat,
              amount: a,
              date: _date,
              note: _note.text,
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
              if (!await confirm(context, title: context.t('ba_delete_cost_q'), danger: true)) return;
              await widget.d.repo.deleteExpense(e!.id);
              if (context.mounted) Navigator.pop(context);
            },
          ),
      ],
    ),
  );
}

class _SplitSheet extends StatefulWidget {
  final AdminData d;
  final String month;
  final double suggested;
  final MonthFees? old;
  const _SplitSheet({required this.d, required this.month, required this.suggested, this.old});

  @override
  State<_SplitSheet> createState() => _SplitSheetState();
}

class _SplitSheetState extends State<_SplitSheet> {
  late String _mode = widget.old?.mode ?? 'equal';
  late final _total = TextEditingController(text: numText(widget.old?.total ?? widget.suggested));

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final units = d.allUnits;
    final parts = BMath.split(numOf(_total), units, _mode);
    final missing = _mode != 'equal' && units.any((u) => (_mode == 'area' ? u.area : u.share) <= 0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(context.t('ba_split_fees'), style: Theme.of(context).textTheme.titleLarge),
          const Gap(12),
          AmountField(controller: _total, label: context.t('ba_total_to_split'), onChanged: (_) => setState(() {})),
          Padding(
            padding: const EdgeInsets.all(4),
            child: Text(context.tf('ba_month_costs_is', {'amount': Money.format(widget.suggested)}), style: Theme.of(context).textTheme.bodySmall),
          ),
          const Gap(8),
          ChoiceRow<String>(
            values: const ['equal', 'area', 'share'],
            selected: _mode,
            label: (v) => context.t('ba_split_$v'),
            onChanged: (v) => setState(() => _mode = v),
          ),
          if (missing)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(context.t('ba_split_missing'), style: const TextStyle(color: _orange)),
            ),
          const Gap(8),
          for (final u in units)
            ListTile(dense: true, title: Text(d.aptName(u.aptId)), trailing: MoneyText(parts[u.aptId] ?? 0)),
          const Gap(8),
          FilledButton.icon(
            icon: const Icon(Icons.save_rounded),
            label: Text(context.t('save')),
            onPressed: numOf(_total) <= 0
                ? null
                : () async {
                    final old = widget.old?.items ?? const <String, FeeItem>{};
                    final items = <String, FeeItem>{
                      for (final u in units)
                        u.aptId: FeeItem(
                          aptName: d.aptName(u.aptId),
                          amount: parts[u.aptId] ?? 0,
                          // keep what was already paid
                          paid: (old[u.aptId]?.paid ?? 0).clamp(0, parts[u.aptId] ?? 0).toDouble(),
                          paidAt: old[u.aptId]?.paidAt,
                        ),
                    };
                    await d.repo.saveFees(MonthFees(month: widget.month, mode: _mode, total: numOf(_total), items: items));
                    if (context.mounted) Navigator.pop(context);
                  },
          ),
        ],
      ),
    );
  }
}
