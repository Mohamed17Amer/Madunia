import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/building/building_math.dart';
import '../../core/io/table_export.dart';
import '../../core/l10n/l10n.dart';
import '../../core/models/apartment.dart';
import '../../core/models/building_admin.dart';
import '../../core/router/nav.dart';
import '../../core/services/places_repo.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/launch.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../subscription/sub_banner.dart';
import 'admin_common.dart';
import 'admin_money_tabs.dart';
import 'admin_ops_tabs.dart';

/// "إدارة العمارة" — owner mode: units, rents, shared costs & fees,
/// upkeep, staff and the monthly report. Only the building owner
/// (or the platform owner) can open it.
class BuildingAdminPage extends StatelessWidget {
  final String buildingId;
  const BuildingAdminPage({super.key, required this.buildingId});

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    return StreamBuilder<Building?>(
      stream: const PlacesRepo().watchBuilding(buildingId),
      builder: (context, snap) {
        final b = snap.data;
        if (snap.connectionState == ConnectionState.waiting && b == null) {
          return const Scaffold(body: LoadingView());
        }
        if (b == null || me == null) {
          return Scaffold(appBar: AppBar(), body: EmptyState(icon: Icons.search_off_rounded, title: context.t('not_found')));
        }
        if (!(me.isPlatformOwner || b.ownerId == me.id)) {
          return Scaffold(
            appBar: AppBar(title: Text(b.name)),
            body: EmptyState(icon: Icons.lock_rounded, title: context.t('no_access'), message: context.t('ba_owner_only')),
          );
        }
        return _AdminShell(building: b, readOnly: !me.isPlatformOwner && b.sub.readOnly());
      },
    );
  }
}

class _AdminShell extends StatefulWidget {
  final Building building;
  final bool readOnly;
  const _AdminShell({required this.building, this.readOnly = false});

  @override
  State<_AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<_AdminShell> {
  late final AdminData _d = AdminData(widget.building.id)..readOnly = widget.readOnly;
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _d.addListener(_onData);
  }

  void _onData() {
    if (_scheduled || !_d.ready || !mounted) return;
    _scheduled = true;
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) scheduleOwnerReminders(context, _d).catchError((_) {});
    });
  }

  @override
  void didUpdateWidget(covariant _AdminShell old) {
    super.didUpdateWidget(old);
    _d.readOnly = widget.readOnly;
  }

  @override
  void dispose() {
    _d.removeListener(_onData);
    _d.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tabs = [
      (Icons.dashboard_rounded, 'ba_tab_overview'),
      (Icons.door_front_door_rounded, 'ba_tab_units'),
      (Icons.key_rounded, 'ba_tab_rents'),
      (Icons.receipt_long_rounded, 'ba_tab_costs'),
      (Icons.build_circle_rounded, 'ba_tab_maint'),
      (Icons.engineering_rounded, 'ba_tab_staff'),
      (Icons.summarize_rounded, 'ba_tab_report'),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text('${context.t('ba_title')} — ${widget.building.name}'),
          actions: [
            IconButton(
              tooltip: context.t('sub_title'),
              icon: const Icon(Icons.workspace_premium_rounded),
              onPressed: () => context.open('/subscription/building/${widget.building.id}'),
            ),
            const ShotButton(),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [for (final t in tabs) Tab(icon: Icon(t.$1, size: 20), text: context.t(t.$2))],
          ),
        ),
        body: Column(
          children: [
            if (widget.building.sub.needsAttention())
              SubBanner(sub: widget.building.sub, type: 'building', id: widget.building.id, canAct: true),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() => ListenableBuilder(
          listenable: _d,
          builder: (context, _) => !_d.ready
              ? const LoadingView()
              : TabBarView(
                  children: [
                    _Overview(d: _d),
                    UnitsTab(d: _d),
                    RentsTab(d: _d),
                    CostsTab(d: _d),
                    MaintTab(d: _d),
                    StaffTab(d: _d),
                    _ReportTab(d: _d, building: widget.building),
                  ],
                ),
        );
}

// ---------------- overview ----------------

class _Overview extends StatelessWidget {
  final AdminData d;
  const _Overview({required this.d});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final month = BMath.monthKey(now);
    final apts = d.apartments!;
    final rented = apts.where((a) => d.leaseOf(a.id) != null).length;
    final vacant = apts.where((a) => d.leaseOf(a.id) == null && d.unit(a.id).occupancy == 'vacant').length;
    final r = MonthReport.build(month, d.rents!, d.fees[month], d.expenses, now);
    final lateRents = d.rents!.where((x) => x.isLate(now)).toList();
    final lateSum = lateRents.fold(0.0, (s, x) => s + x.left);
    final upkeep = d.maint.where((t) => t.daysLeft(now) <= 7).toList();
    final ending = d.leases!.where((l) => l.active && l.daysLeft(now) <= 60).toList()..sort((a, b) => a.end.compareTo(b.end));
    return Constrained(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          StatGrid(children: [
            StatTile(label: context.t('ba_units'), value: '${apts.length}', icon: Icons.door_front_door_rounded),
            StatTile(label: context.t('ba_rented'), value: '$rented', icon: Icons.key_rounded, color: const Color(0xFF2E7D6B)),
            StatTile(label: context.t('ba_vacant'), value: '$vacant', icon: Icons.no_meeting_room_rounded, color: const Color(0xFFC77700)),
            StatTile(
              label: context.t('ba_late_rents'),
              value: '${lateRents.length} • ${Money.format(lateSum)}',
              icon: Icons.warning_amber_rounded,
              color: lateRents.isEmpty ? null : Theme.of(context).colorScheme.error,
              onTap: () => DefaultTabController.of(context).animateTo(2),
            ),
            StatTile(label: context.t('ba_month_income'), value: Money.format(r.income), icon: Icons.trending_up_rounded, color: const Color(0xFF2E7D6B)),
            StatTile(label: context.t('ba_month_expenses'), value: Money.format(r.expenses), icon: Icons.trending_down_rounded),
            StatTile(label: context.t('ba_balance'), value: Money.format(r.balance), icon: Icons.account_balance_wallet_rounded),
            StatTile(
              label: context.t('ba_fees_left'),
              value: Money.format(d.fees[month]?.left ?? 0),
              icon: Icons.payments_rounded,
              onTap: () => DefaultTabController.of(context).animateTo(3),
            ),
          ]),
          const Gap(16),
          SectionTitle(context.t('ba_upkeep_soon')),
          if (upkeep.isEmpty)
            Text(context.t('ba_nothing_soon'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))
          else
            for (final t in upkeep)
              Card(
                child: ListTile(
                  leading: Icon(Icons.build_circle_rounded, color: dueColor(context, t.daysLeft(now))),
                  title: Text(t.title),
                  subtitle: Text('${Dates.day(t.nextDue)} • ${daysLeftText(context, t.daysLeft(now))}'),
                  onTap: () => DefaultTabController.of(context).animateTo(4),
                ),
              ),
          const Gap(16),
          SectionTitle(context.t('ba_leases_ending')),
          if (ending.isEmpty)
            Text(context.t('ba_nothing_soon'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))
          else
            for (final l in ending)
              Card(
                child: ListTile(
                  leading: Icon(Icons.assignment_late_rounded, color: dueColor(context, l.daysLeft(now) - 23)),
                  title: Text('${l.aptName} — ${l.tenantName}'),
                  subtitle: Text('${Dates.day(l.end)} • ${daysLeftText(context, l.daysLeft(now))}'),
                  trailing: l.tenantPhone.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.chat_rounded),
                          onPressed: () => Launch.whatsapp(
                            l.tenantPhone,
                            context.tf('ba_wa_lease_end', {'name': l.tenantName, 'apt': l.aptName, 'date': Dates.day(l.end)}),
                          ),
                        ),
                ),
              ),
        ],
      ),
    );
  }
}

// ---------------- report ----------------

class _ReportTab extends StatefulWidget {
  final AdminData d;
  final Building building;
  const _ReportTab({required this.d, required this.building});

  @override
  State<_ReportTab> createState() => _ReportTabState();
}

class _ReportTabState extends State<_ReportTab> {
  DateTime _month = BMath.monthStart(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final key = BMath.monthKey(_month);
    final r = MonthReport.build(key, d.rents!, d.fees[key], d.expenses, DateTime.now());
    final rents = d.rents!.where((x) => BMath.monthKey(x.month) == key).toList();
    final costs = d.expenses.where((x) => BMath.monthKey(x.date) == key).toList();
    return Constrained(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          MonthSwitcher(month: _month, onChanged: (m) => setState(() => _month = m)),
          const Gap(8),
          StatGrid(children: [
            StatTile(label: context.t('ba_rent_due'), value: Money.format(r.rentDue), icon: Icons.key_rounded),
            StatTile(label: context.t('ba_rent_collected'), value: Money.format(r.rentCollected), icon: Icons.done_all_rounded, color: const Color(0xFF2E7D6B)),
            StatTile(label: context.t('ba_fees_due'), value: Money.format(r.feesDue), icon: Icons.payments_rounded),
            StatTile(label: context.t('ba_fees_collected'), value: Money.format(r.feesCollected), icon: Icons.done_rounded, color: const Color(0xFF2E7D6B)),
            StatTile(label: context.t('ba_month_expenses'), value: Money.format(r.expenses), icon: Icons.trending_down_rounded),
            StatTile(label: context.t('ba_balance'), value: Money.format(r.balance), icon: Icons.account_balance_wallet_rounded),
          ]),
          const Gap(12),
          if (r.byCategory.isNotEmpty) ...[
            SectionTitle(context.t('ba_by_category')),
            for (final e in r.byCategory.entries)
              ListTile(dense: true, title: Text(context.t('ba_cat_${e.key}')), trailing: MoneyText(e.value)),
          ],
          const Gap(12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                icon: const Icon(Icons.picture_as_pdf_rounded),
                label: Text(context.t('ba_export_report')),
                onPressed: () => showExportSheet(context, _table(context, r, rents, costs), fileBase: 'report_${widget.building.name}_$key'),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.chat_rounded),
                label: Text(context.t('ba_share_whatsapp')),
                onPressed: () => Launch.whatsappShare(_summary(context, r)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _summary(BuildContext context, MonthReport r) => [
    '🏢 ${widget.building.name} — ${Dates.monthLabel(_month, ar: context.isAr)}',
    '${context.t('ba_rent_collected')}: ${Money.format(r.rentCollected)} / ${Money.format(r.rentDue)}',
    '${context.t('ba_fees_collected')}: ${Money.format(r.feesCollected)} / ${Money.format(r.feesDue)}',
    '${context.t('ba_month_expenses')}: ${Money.format(r.expenses)}',
    for (final e in r.byCategory.entries) '  • ${context.t('ba_cat_${e.key}')}: ${Money.format(e.value)}',
    '${context.t('ba_balance')}: ${Money.format(r.balance)}',
    if (r.lateRents > 0) '${context.t('ba_late_rents')}: ${r.lateRents}',
  ].join('\n');

  ExportTable _table(BuildContext context, MonthReport r, List<RentBill> rents, List<CommonExpense> costs) => ExportTable(
    title: '${context.t('ba_report_title')} — ${widget.building.name} — ${Dates.monthLabel(_month, ar: context.isAr)}',
    headers: [context.t('ba_col_type'), context.t('ba_col_item'), context.t('ba_col_amount'), context.t('ba_col_paid'), context.t('ba_col_date')],
    rows: [
      for (final x in rents)
        [context.t('ba_tab_rents'), '${x.aptName} — ${x.tenantName}', Money.format(x.amount), Money.format(x.paid), Dates.day(x.paidAt ?? x.due)],
      for (final e in (widget.d.fees[BMath.monthKey(_month)]?.items.entries ?? const <MapEntry<String, FeeItem>>[]))
        [context.t('ba_fees'), e.value.aptName, Money.format(e.value.amount), Money.format(e.value.paid), Dates.day(e.value.paidAt)],
      for (final c in costs) [context.t('ba_cat_${c.category}'), c.title, Money.format(-c.amount), '', Dates.day(c.date)],
    ],
    footer: [
      '${context.t('ba_month_income')}: ${Money.format(r.income)}',
      '${context.t('ba_month_expenses')}: ${Money.format(r.expenses)}',
      '${context.t('ba_balance')}: ${Money.format(r.balance)}',
    ],
  );
}
