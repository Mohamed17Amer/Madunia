import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/models/subscription.dart';
import '../../core/services/places_repo.dart';
import '../../core/services/sub_share_service.dart';
import '../../core/services/subs_repo.dart';
import '../../core/services/users_repo.dart';
import '../../core/session/perms.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/launch.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/ui.dart';

const _subGreen = Color(0xFF2E7D6B);
const _subAmber = Color(0xFFC77700);
const _payMethods = ['cash', 'instapay', 'wallet', 'bank'];

Color subColor(BuildContext context, SubStatus s) => switch (s) {
  SubStatus.exempt => Colors.blueGrey,
  SubStatus.trial => const Color(0xFF3B6FB6),
  SubStatus.active => _subGreen,
  SubStatus.grace => _subAmber,
  SubStatus.expired => Theme.of(context).colorScheme.error,
};

String subStatusText(BuildContext context, Subscription sub) {
  final s = sub.status();
  final d = sub.daysLeft();
  final base = context.t('sub_s_${s.name}');
  if ((s == SubStatus.trial || s == SubStatus.active) && d != null) return '$base · ${context.tf('ba_days_left', {'n': d})}';
  return base;
}

/// (type, id, name, sub) of the place this page is about, live.
Stream<(String, Subscription, bool)> _watchTarget(String type, String id, AppUser me) {
  if (type == 'building') {
    return const PlacesRepo().watchBuilding(id).map((b) =>
        (b?.name ?? id, b?.sub ?? Subscription.none, b != null && (me.isPlatformOwner || b.ownerId == me.id)));
  }
  return const PlacesRepo().watchApartment(id).map((Apartment? a) =>
      (a?.name ?? id, a?.sub ?? Subscription.none, a != null && Perms.canManageApartment(me, a)));
}

// =================================================================== customer

/// "اشتراكي": status, plans, how to pay, and a renewal request.
class MySubscriptionPage extends StatelessWidget {
  final String type; // apartment | building
  final String id;
  const MySubscriptionPage({super.key, required this.type, required this.id});

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    if (me == null) return const Scaffold(body: LoadingView());
    return Scaffold(
      appBar: AppBar(title: Text(context.t('sub_title'))),
      body: StreamView<(String, Subscription, bool)>(
        stream: _watchTarget(type, id, me),
        builder: (context, t) {
          final (name, sub, allowed) = t;
          if (!allowed) return EmptyState(icon: Icons.lock_rounded, title: context.t('no_access'));
          final s = sub.status();
          return Constrained(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: ListTile(
                    leading: Icon(type == 'building' ? Icons.apartment_rounded : Icons.home_rounded, color: subColor(context, s)),
                    title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(subStatusText(context, sub)),
                    trailing: Pill(context.t('sub_s_${s.name}'), color: subColor(context, s)),
                  ),
                ),
                if (s != SubStatus.exempt) ...[
                  const Gap(8),
                  StatGrid(children: [
                    StatTile(label: context.t('sub_plan'), value: sub.planName.isEmpty ? '—' : sub.planName, icon: Icons.workspace_premium_rounded),
                    StatTile(
                      label: context.t(s == SubStatus.trial ? 'sub_trial_ends' : 'sub_ends'),
                      value: sub.paidOrTrialEnd == null ? '—' : Dates.day(sub.paidOrTrialEnd!),
                      icon: Icons.event_rounded,
                    ),
                    if (sub.maxResidents > 0)
                      StatTile(label: context.t('sub_max_residents'), value: '${sub.maxResidents}', icon: Icons.people_alt_rounded),
                    if (sub.maxApartments > 0)
                      StatTile(label: context.t('sub_max_apartments'), value: '${sub.maxApartments}', icon: Icons.door_front_door_rounded),
                  ]),
                ],
                if (s == SubStatus.exempt)
                  Padding(padding: const EdgeInsets.all(8), child: Text(context.t('sub_exempt_hint'))),
                if (type == 'apartment' && s != SubStatus.exempt && sub.monthlyFee > 0) ...[
                  const Gap(16),
                  _ShareSection(aptId: id, sub: sub, me: me),
                ],
                const Gap(16),
                SectionTitle(context.t('sub_plans')),
                StreamView<List<SubPlan>>(
                  stream: const SubsRepo().watchPlans(scope: type, activeOnly: true),
                  builder: (context, plans) => plans.isEmpty
                      ? Text(context.t('sub_no_plans'))
                      : Column(children: [for (final p in plans) _PlanCard(plan: p, current: p.id == sub.planId)]),
                ),
                const Gap(16),
                StreamView<SubSettings>(
                  stream: const SubsRepo().watchSettings(),
                  builder: (context, st) => _HowToPay(settings: st, type: type, id: id, name: name, me: me),
                ),
                if (me.isPlatformOwner) ...[
                  const Gap(16),
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.admin_panel_settings_rounded),
                    label: Text(context.t('sub_manage')),
                    onPressed: () => showAppSheet<void>(
                      context,
                      SubAdminSheet(type: type, id: id, name: name, sub: sub),
                      scroll: true,
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  final SubPlan plan;
  final bool current;
  const _PlanCard({required this.plan, this.current = false});

  @override
  Widget build(BuildContext context) => Card(
    shape: current
        ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: _subGreen, width: 2))
        : null,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(plan.name, style: Theme.of(context).textTheme.titleMedium)),
            if (current) Pill(context.t('sub_current'), color: _subGreen),
          ]),
          const Gap(4),
          Text(context.tf('sub_price_per', {'price': Money.format(plan.price), 'n': plan.months}),
              style: const TextStyle(fontWeight: FontWeight.w700)),
          if (plan.maxResidents > 0) Text('• ${context.tf('sub_upto_residents', {'n': plan.maxResidents})}'),
          if (plan.maxApartments > 0) Text('• ${context.tf('sub_upto_apartments', {'n': plan.maxApartments})}'),
          for (final f in plan.features) Text('• $f'),
        ],
      ),
    ),
  );
}

class _HowToPay extends StatelessWidget {
  final SubSettings settings;
  final String type;
  final String id;
  final String name;
  final AppUser me;
  const _HowToPay({required this.settings, required this.type, required this.id, required this.name, required this.me});

  @override
  Widget build(BuildContext context) {
    final st = settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(context.t('sub_how_to_pay')),
        if (st.instapay.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.account_balance_rounded),
            title: const Text('InstaPay'),
            subtitle: Text(st.instapay),
            trailing: IconButton(icon: const Icon(Icons.copy_rounded), onPressed: () => Launch.copy(st.instapay)),
          ),
        if (st.wallet.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.account_balance_wallet_rounded),
            title: Text(context.t('ba_m_wallet')),
            subtitle: Text(st.wallet),
            trailing: IconButton(icon: const Icon(Icons.copy_rounded), onPressed: () => Launch.copy(st.wallet)),
          ),
        if (st.note.isNotEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(st.note)),
        const Gap(8),
        FilledButton.icon(
          icon: const Icon(Icons.send_rounded),
          label: Text(context.t('sub_request')),
          onPressed: () async {
            final msg = context.tf('sub_request_wa', {'name': me.displayName, 'place': name});
            await const SubsRepo().request(type: type, id: id, name: name, me: me, message: msg);
            if (!context.mounted) return;
            showSnack(context, context.t('sub_request_sent'));
            if (st.whatsapp.isNotEmpty) await Launch.whatsapp(st.whatsapp, msg);
          },
        ),
      ],
    );
  }
}

// ============================================================ platform owner

/// Platform owner: one place's subscription — require / exempt, trial,
/// activate or renew a plan (records the payment), stop.
class SubAdminSheet extends StatefulWidget {
  final String type;
  final String id;
  final String name;
  final Subscription sub;
  const SubAdminSheet({super.key, required this.type, required this.id, required this.name, required this.sub});

  @override
  State<SubAdminSheet> createState() => _SubAdminSheetState();
}

class _SubAdminSheetState extends State<SubAdminSheet> {
  final _repo = const SubsRepo();
  bool _busy = false;
  SubPlan? _plan;
  final _months = TextEditingController();
  final _amount = TextEditingController();
  final _trial = TextEditingController();
  final _note = TextEditingController();
  String _method = 'instapay';

  AppUser get _me => context.read<SessionCubit>().state.user!;

  Future<void> _run(Future<void> Function() f, String doneKey) async {
    setState(() => _busy = true);
    try {
      await f();
      if (mounted) {
        showSnack(context, context.t(doneKey));
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) showSnack(context, context.t('err_generic'), error: true);
      setState(() => _busy = false);
    }
  }

  void _pickPlan(SubPlan p) => setState(() {
    _plan = p;
    _months.text = '${p.months}';
    _amount.text = p.price == 0 ? '' : Money.format(p.price, withCurrency: false).replaceAll(',', '');
  });

  @override
  Widget build(BuildContext context) {
    final sub = widget.sub;
    final s = sub.status();
    return StreamView<SubSettings>(
      stream: _repo.watchSettings(),
      builder: (context, st) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.name, style: Theme.of(context).textTheme.titleLarge),
            Text(subStatusText(context, sub), style: TextStyle(color: subColor(context, s))),
            if (sub.updatedByName.isNotEmpty)
              Text(context.tf('sub_last_change', {'name': sub.updatedByName}), style: Theme.of(context).textTheme.bodySmall),
            const Gap(8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: sub.required,
              title: Text(context.t('sub_required')),
              subtitle: Text(context.t(sub.required ? 'sub_required_on' : 'sub_required_off')),
              onChanged: _busy
                  ? null
                  : (v) async {
                      if (v) {
                        await _run(
                          () => _repo.require(widget.type, widget.id, _me, trialDays: st.trialDays, graceDays: st.graceDays),
                          'sub_done_required',
                        );
                      } else {
                        final ok = await confirm(context, title: context.t('sub_exempt_q'), message: context.t('sub_exempt_msg'));
                        if (ok) await _run(() => _repo.exempt(widget.type, widget.id, _me), 'sub_done_exempt');
                      }
                    },
            ),
            if (sub.required) ...[
              const Divider(),
              SectionTitle(context.t('sub_activate')),
              StreamView<List<SubPlan>>(
                stream: _repo.watchPlans(scope: widget.type, activeOnly: true),
                builder: (context, plans) {
                  if (plans.isEmpty) return Text(context.t('sub_no_plans_owner'));
                  return Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final p in plans)
                        ChoiceChip(
                          label: Text('${p.name} · ${Money.format(p.price)}'),
                          selected: _plan?.id == p.id,
                          onSelected: (_) => _pickPlan(p),
                        ),
                    ],
                  );
                },
              ),
              if (_plan != null) ...[
                const Gap(10),
                Row(children: [
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: _months,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: context.t('sub_months')),
                    ),
                  ),
                  const Gap(8),
                  Expanded(child: AmountField(controller: _amount, label: context.t('sub_paid_amount'), allowZero: true)),
                ]),
                const Gap(8),
                ChoiceRow<String>(
                  values: _payMethods,
                  selected: _method,
                  label: (v) => context.t('ba_m_$v'),
                  onChanged: (v) => setState(() => _method = v),
                ),
                const Gap(8),
                TextField(controller: _note, decoration: InputDecoration(labelText: context.t('ba_notes'))),
                const Gap(8),
                FilledButton.icon(
                  icon: const Icon(Icons.verified_rounded),
                  label: Text(context.t(s == SubStatus.active ? 'sub_renew' : 'sub_activate_btn')),
                  onPressed: _busy
                      ? null
                      : () => _run(
                            () => _repo.activate(
                              type: widget.type,
                              id: widget.id,
                              name: widget.name,
                              actor: _me,
                              current: sub,
                              plan: _plan!,
                              months: (int.tryParse(_months.text.trim()) ?? _plan!.months).clamp(1, 60),
                              amount: Money.parse(_amount.text) ?? 0,
                              method: _method,
                              note: _note.text,
                            ),
                            'sub_done_activated',
                          ),
                ),
              ],
              const Divider(),
              Row(children: [
                SizedBox(
                  width: 110,
                  child: TextField(
                    controller: _trial..text = _trial.text.isEmpty ? '${st.trialDays}' : _trial.text,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: context.t('sub_trial_days')),
                  ),
                ),
                const Gap(8),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.card_giftcard_rounded),
                    label: Text(context.t('sub_give_trial')),
                    onPressed: _busy
                        ? null
                        : () => _run(
                              () => _repo.setTrial(widget.type, widget.id, _me, (int.tryParse(_trial.text.trim()) ?? st.trialDays).clamp(1, 365)),
                              'sub_done_trial',
                            ),
                  ),
                ),
              ]),
              const Gap(8),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                icon: const Icon(Icons.block_rounded),
                label: Text(context.t('sub_stop')),
                onPressed: _busy
                    ? null
                    : () async {
                        final ok = await confirm(context, title: context.t('sub_stop_q'), message: context.t('sub_stop_msg'), danger: true);
                        if (ok) await _run(() => _repo.stop(widget.type, widget.id, _me), 'sub_done_stopped');
                      },
              ),
              const Divider(),
              SectionTitle(context.t('sub_payments')),
              StreamView<List<SubPayment>>(
                stream: _repo.watchPayments(targetId: widget.id),
                builder: (context, list) => list.isEmpty
                    ? Text(context.t('sub_no_payments'))
                    : Column(children: [
                        for (final p in list.take(20))
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.receipt_rounded),
                            title: Text('${p.planName} · ${context.tf('sub_n_months', {'n': p.months})}'),
                            subtitle: Text('${p.from == null ? '' : Dates.day(p.from!)} → ${p.to == null ? '' : Dates.day(p.to!)} · ${context.t('ba_m_${p.method}')}${p.note.isEmpty ? '' : ' · ${p.note}'}'),
                            trailing: MoneyText(p.amount),
                          ),
                      ]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Platform owner console: who pays, requests, plans, settings.
class PlatformSubsPage extends StatelessWidget {
  const PlatformSubsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    if (me == null || !me.isPlatformOwner) {
      return Scaffold(appBar: AppBar(), body: EmptyState(icon: Icons.lock_rounded, title: context.t('no_access')));
    }
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.t('sub_console')),
          bottom: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
            Tab(text: context.t('sub_tab_customers')),
            Tab(text: context.t('sub_tab_requests')),
            Tab(text: context.t('sub_tab_plans')),
            Tab(text: context.t('sub_tab_settings')),
          ]),
        ),
        body: const TabBarView(children: [_CustomersTab(), _RequestsTab(), _PlansTab(), _SettingsTab()]),
      ),
    );
  }
}

class _Target {
  final String type;
  final String id;
  final String name;
  final Subscription sub;
  const _Target(this.type, this.id, this.name, this.sub);
}

class _CustomersTab extends StatefulWidget {
  const _CustomersTab();
  @override
  State<_CustomersTab> createState() => _CustomersTabState();
}

class _CustomersTabState extends State<_CustomersTab> {
  String _f = 'required';
  final _apts = const PlacesRepo().watchApartments();
  final _blds = const PlacesRepo().watchBuildings();

  bool _keep(_Target t) => _keepF(t, _f);

  bool _keepF(_Target t, String f) {
    final s = t.sub.status();
    return switch (f) {
      'required' => t.sub.required,
      'soon' => t.sub.required && t.sub.needsAttention() && s != SubStatus.expired,
      'expired' => s == SubStatus.expired,
      'exempt' => !t.sub.required,
      _ => true,
    };
  }

  @override
  Widget build(BuildContext context) => StreamView<List<Building>>(
    stream: _blds,
    builder: (context, blds) => StreamView<List<Apartment>>(
      stream: _apts,
      builder: (context, apts) {
        final all = [
          for (final b in blds) _Target('building', b.id, b.name, b.sub),
          for (final a in apts.where((a) => !a.isDemo)) _Target('apartment', a.id, a.name, a.sub),
        ];
        final shown = all.where(_keep).toList()..sort((a, b) => a.name.compareTo(b.name));
        return Constrained(
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              ChoiceRow<String>(
                values: const ['required', 'soon', 'expired', 'exempt', 'all'],
                selected: _f,
                label: (v) => '${context.t('sub_f_$v')} (${all.where((t) => _keepF(t, v)).length})',
                onChanged: (v) => setState(() => _f = v),
              ),
              const Gap(8),
              if (shown.isEmpty) EmptyState(icon: Icons.workspace_premium_outlined, title: context.t('sub_none_here')),
              for (final t in shown)
                Card(
                  child: ListTile(
                    leading: Icon(t.type == 'building' ? Icons.apartment_rounded : Icons.home_rounded),
                    title: Text(t.name),
                    subtitle: Text([
                      subStatusText(context, t.sub),
                      if (t.sub.planName.isNotEmpty) t.sub.planName,
                    ].join(' · ')),
                    trailing: Pill(context.t('sub_s_${t.sub.status().name}'), color: subColor(context, t.sub.status())),
                    onTap: () => showAppSheet<void>(context, SubAdminSheet(type: t.type, id: t.id, name: t.name, sub: t.sub), scroll: true),
                  ),
                ),
            ],
          ),
        );
      },
    ),
  );
}

class _RequestsTab extends StatelessWidget {
  const _RequestsTab();

  @override
  Widget build(BuildContext context) => StreamView<List<SubRequest>>(
    stream: const SubsRepo().watchRequests(),
    builder: (context, list) => list.isEmpty
        ? EmptyState(icon: Icons.inbox_rounded, title: context.t('sub_no_requests'))
        : Constrained(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                for (final r in list)
                  Card(
                    child: ListTile(
                      leading: Icon(r.targetType == 'building' ? Icons.apartment_rounded : Icons.home_rounded),
                      title: Text('${r.targetName} — ${r.requesterName}'),
                      subtitle: Text([if (r.createdAt != null) Dates.dayTime(r.createdAt!), if (r.phone.isNotEmpty) r.phone].join(' · ')),
                      onTap: () async {
                        final tgt = await SubsRepo.target(r.targetType, r.targetId).get();
                        if (!context.mounted) return;
                        final sub = Subscription.fromMap(Map<String, dynamic>.from((tgt.data()?['sub'] as Map?) ?? const {}));
                        await showAppSheet<void>(
                          context,
                          SubAdminSheet(type: r.targetType, id: r.targetId, name: r.targetName, sub: sub),
                          scroll: true,
                        );
                      },
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (r.phone.isNotEmpty)
                            IconButton(icon: const Icon(Icons.chat_rounded), onPressed: () => Launch.whatsapp(r.phone, '')),
                          IconButton(
                            tooltip: context.t('sub_request_done'),
                            icon: const Icon(Icons.done_all_rounded),
                            onPressed: () => const SubsRepo().closeRequest(r.id),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
  );
}

class _PlansTab extends StatelessWidget {
  const _PlansTab();

  @override
  Widget build(BuildContext context) => Scaffold(
    floatingActionButton: FloatingActionButton.extended(
      heroTag: 'add_plan',
      icon: const Icon(Icons.add_rounded),
      label: Text(context.t('sub_new_plan')),
      onPressed: () => showAppSheet<void>(context, const _PlanEditor(), scroll: true),
    ),
    body: StreamView<List<SubPlan>>(
      stream: const SubsRepo().watchPlans(),
      builder: (context, plans) => plans.isEmpty
          ? EmptyState(icon: Icons.workspace_premium_outlined, title: context.t('sub_no_plans_owner'))
          : Constrained(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
                children: [
                  for (final p in plans)
                    Card(
                      child: ListTile(
                        leading: Icon(p.scope == 'building' ? Icons.apartment_rounded : Icons.home_rounded,
                            color: p.active ? _subGreen : Colors.grey),
                        title: Text(p.name),
                        subtitle: Text([
                          context.tf('sub_price_per', {'price': Money.format(p.price), 'n': p.months}),
                          if (p.maxResidents > 0) context.tf('sub_upto_residents', {'n': p.maxResidents}),
                          if (p.maxApartments > 0) context.tf('sub_upto_apartments', {'n': p.maxApartments}),
                          if (!p.active) context.t('sub_plan_hidden'),
                        ].join(' · ')),
                        onTap: () => showAppSheet<void>(context, _PlanEditor(edit: p), scroll: true),
                      ),
                    ),
                ],
              ),
            ),
    ),
  );
}

class _PlanEditor extends StatefulWidget {
  final SubPlan? edit;
  const _PlanEditor({this.edit});
  @override
  State<_PlanEditor> createState() => _PlanEditorState();
}

class _PlanEditorState extends State<_PlanEditor> {
  late final e = widget.edit;
  late final _name = TextEditingController(text: e?.name ?? '');
  late final _price = TextEditingController(text: e == null || e!.price == 0 ? '' : '${e!.price}'.replaceAll(RegExp(r'\.0$'), ''));
  late final _months = TextEditingController(text: '${e?.months ?? 1}');
  late final _maxR = TextEditingController(text: '${e?.maxResidents ?? 0}');
  late final _maxA = TextEditingController(text: '${e?.maxApartments ?? 0}');
  late final _features = TextEditingController(text: (e?.features ?? const []).join('\n'));
  late final _order = TextEditingController(text: '${e?.order ?? 0}');
  late String _scope = e?.scope ?? 'apartment';
  late bool _active = e?.active ?? true;

  int _int(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(context.t(e == null ? 'sub_new_plan' : 'sub_edit_plan'), style: Theme.of(context).textTheme.titleLarge),
        const Gap(12),
        ChoiceRow<String>(
          values: const ['apartment', 'building'],
          selected: _scope,
          label: (v) => context.t('sub_scope_$v'),
          onChanged: (v) => setState(() => _scope = v),
        ),
        const Gap(10),
        TextField(controller: _name, decoration: InputDecoration(labelText: context.t('sub_plan_name'))),
        const Gap(10),
        Row(children: [
          Expanded(child: AmountField(controller: _price, label: context.t('sub_price'), allowZero: true)),
          const Gap(8),
          SizedBox(
            width: 120,
            child: TextField(
              controller: _months,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: context.t('sub_months')),
            ),
          ),
        ]),
        const Gap(10),
        TextField(
          controller: _scope == 'building' ? _maxA : _maxR,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: context.t(_scope == 'building' ? 'sub_max_apartments' : 'sub_max_residents'),
            helperText: context.t('sub_zero_unlimited'),
          ),
        ),
        const Gap(10),
        TextField(
          controller: _features,
          minLines: 3,
          maxLines: 8,
          decoration: InputDecoration(labelText: context.t('sub_features'), helperText: context.t('sub_features_hint')),
        ),
        const Gap(10),
        TextField(controller: _order, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: context.t('sub_order'))),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _active,
          onChanged: (v) => setState(() => _active = v),
          title: Text(context.t('sub_plan_active')),
        ),
        FilledButton(
          onPressed: () async {
            if (_name.text.trim().isEmpty) return;
            await const SubsRepo().savePlan(SubPlan(
              id: e?.id ?? '',
              name: _name.text,
              scope: _scope,
              price: Money.parse(_price.text) ?? 0,
              months: _int(_months).clamp(1, 60),
              maxResidents: _scope == 'apartment' ? _int(_maxR) : 0,
              maxApartments: _scope == 'building' ? _int(_maxA) : 0,
              features: _features.text.split('\n'),
              active: _active,
              order: _int(_order),
            ));
            if (context.mounted) Navigator.pop(context);
          },
          child: Text(context.t('save')),
        ),
        if (e != null)
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            icon: const Icon(Icons.delete_rounded),
            label: Text(context.t('delete')),
            onPressed: () async {
              if (!await confirm(context, title: context.t('sub_delete_plan_q'), message: context.t('sub_delete_plan_msg'), danger: true)) return;
              await const SubsRepo().deletePlan(e!.id);
              if (context.mounted) Navigator.pop(context);
            },
          ),
      ],
    ),
  );
}

class _SettingsTab extends StatelessWidget {
  const _SettingsTab();

  @override
  Widget build(BuildContext context) => StreamView<SubSettings>(
    stream: const SubsRepo().watchSettings(),
    builder: (context, st) => _SettingsForm(initial: st),
  );
}

class _SettingsForm extends StatefulWidget {
  final SubSettings initial;
  const _SettingsForm({required this.initial});
  @override
  State<_SettingsForm> createState() => _SettingsFormState();
}

class _SettingsFormState extends State<_SettingsForm> {
  late final s = widget.initial;
  late final _insta = TextEditingController(text: s.instapay);
  late final _wallet = TextEditingController(text: s.wallet);
  late final _wa = TextEditingController(text: s.whatsapp);
  late final _note = TextEditingController(text: s.note);
  late final _trial = TextEditingController(text: '${s.trialDays}');
  late final _grace = TextEditingController(text: '${s.graceDays}');

  @override
  Widget build(BuildContext context) => Constrained(
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(context.t('sub_settings_hint')),
        const Gap(12),
        TextField(controller: _insta, decoration: const InputDecoration(labelText: 'InstaPay')),
        const Gap(10),
        TextField(controller: _wallet, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: context.t('ba_m_wallet'))),
        const Gap(10),
        TextField(controller: _wa, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: context.t('sub_whatsapp'))),
        const Gap(10),
        TextField(controller: _note, maxLines: 3, decoration: InputDecoration(labelText: context.t('sub_pay_note'))),
        const Gap(10),
        Row(children: [
          Expanded(
            child: TextField(controller: _trial, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: context.t('sub_trial_days'))),
          ),
          const Gap(8),
          Expanded(
            child: TextField(controller: _grace, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: context.t('sub_grace_days'))),
          ),
        ]),
        const Gap(16),
        FilledButton(
          onPressed: () async {
            await const SubsRepo().saveSettings(SubSettings(
              instapay: _insta.text,
              wallet: _wallet.text,
              whatsapp: _wa.text,
              note: _note.text,
              trialDays: (int.tryParse(_trial.text.trim()) ?? 30).clamp(0, 365),
              graceDays: (int.tryParse(_grace.text.trim()) ?? 7).clamp(0, 90),
            ));
            if (context.mounted) showSnack(context, context.t('saved'));
          },
          child: Text(context.t('save')),
        ),
      ],
    ),
  );
}


/// Manager: who shares the monthly subscription (posted on the 28th).
class _ShareSection extends StatelessWidget {
  final String aptId;
  final Subscription sub;
  final AppUser me;
  const _ShareSection({required this.aptId, required this.sub, required this.me});

  @override
  Widget build(BuildContext context) {
    return StreamView<Apartment?>(
      stream: const PlacesRepo().watchApartment(aptId),
      builder: (context, apt) {
        if (apt == null) return const SizedBox.shrink();
        return StreamView<List<AppUser>>(
          stream: const UsersRepo().watchApartment(aptId),
          builder: (context, users) {
            final living = users.where((u) => u.active && u.livesHere).toList()
              ..sort((a, b) => a.displayName.compareTo(b.displayName));
            final inSplit = living.where((u) => !apt.subShareExcluded.contains(u.id)).map((u) => u.id).toList();
            final split = SubShareService.shares(sub.monthlyFee, inSplit);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionTitle(context.t('share_title')),
                Text(
                  context.tf('share_hint', {
                    'monthly': Money.format(sub.monthlyFee),
                    'n': inSplit.length,
                  }),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const Gap(8),
                Card(
                  child: Column(
                    children: [
                      for (final u in living)
                        SwitchListTile(
                          value: !apt.subShareExcluded.contains(u.id),
                          title: Text(u.displayName),
                          subtitle: Text(split.containsKey(u.id)
                              ? Money.format(split[u.id]!)
                              : context.t('share_excluded')),
                          onChanged: (on) {
                            final list = [...apt.subShareExcluded]..remove(u.id);
                            if (!on) list.add(u.id);
                            const PlacesRepo().updateApartment(aptId, me, {'subShareExcluded': list}).catchError((_) {
                              if (context.mounted) showSnack(context, context.t('err_generic'), error: true);
                            });
                          },
                        ),
                      if (living.isEmpty) ListTile(title: Text(context.t('share_nobody'))),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
