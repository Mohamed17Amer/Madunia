import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/services/places_repo.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../common/apt_loader.dart';

/// Name, due day, payment details, rules, privacy, manager.
class ApartmentSettingsPage extends StatelessWidget {
  final String aptId;
  const ApartmentSettingsPage({super.key, required this.aptId});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t('apt_settings')), actions: const [ShotButton()]),
    body: AptLoader(
      aptId: aptId,
      requireManage: true,
      builder: (context, d) => _Form(data: d),
    ),
  );
}

class _Form extends StatefulWidget {
  final AptData data;
  const _Form({required this.data});

  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  late final Apartment a = widget.data.apt;
  late final _name = TextEditingController(text: a.name);
  late final _floor = TextEditingController(text: a.floor);
  late final _address = TextEditingController(text: a.address);
  late final _ipHandle = TextEditingController(text: a.payment.instapayHandle);
  late final _ipLink = TextEditingController(text: a.payment.instapayLink);
  late final _wallet = TextEditingController(text: a.payment.walletNumber);
  late final _walletName = TextEditingController(text: a.payment.walletName);
  late final _cash = TextEditingController(text: a.payment.cashNote);
  late final _ussd = TextEditingController(text: a.payment.walletUssd);
  late bool _ipInside = a.payment.instapayInside;
  late final List<PayMethod> _extras = [...a.payment.extras];
  late int _due = a.dueDay;
  late bool _shareLedger = a.shareLedgerWithResidents;
  late bool _seeEachOther = a.residentsSeeEachOther;
  late bool _autoIncome = a.autoIncomeOnConfirm;
  late String _stories = a.storiesMode;
  late bool _chat = a.chatEnabled;
  late final List<String> _rules = [...(a.rules.isEmpty ? Apartment.defaultRules : a.rules)];
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _floor, _address, _ipHandle, _ipLink, _wallet, _walletName, _cash, _ussd]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    await const PlacesRepo().updateApartment(a.id, widget.data.me, {
      'name': _name.text.trim().isEmpty ? a.name : _name.text.trim(),
      'floor': _floor.text.trim(),
      'address': _address.text.trim(),
      'dueDay': _due,
      'shareLedgerWithResidents': _shareLedger,
      'storiesMode': _stories,
      'chatEnabled': _chat,
      'residentsSeeEachOther': _seeEachOther,
      'autoIncomeOnConfirm': _autoIncome,
      'rules': _rules.where((r) => r.trim().isNotEmpty).toList(),
      'payment': PaymentInfo(
        instapayHandle: _ipHandle.text,
        instapayLink: _ipLink.text,
        walletNumber: _wallet.text,
        walletName: _walletName.text,
        walletUssd: _ussd.text,
        cashNote: _cash.text,
        instapayInside: _ipInside,
        extras: _extras,
      ).toMap(),
    });
    if (!mounted) return;
    setState(() => _busy = false);
    showSnack(context, context.t('saved'));
  }

  Future<void> _pickManager() async {
    final d = widget.data;
    final picked = await showAppSheet<AppUser>(
      context,
      ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          for (final r in d.residents)
            ListTile(
              leading: Avatar(text: r.initials, color: r.avatarColor, userId: r.id, photoRev: r.photoRev, size: 36),
              title: Text(r.displayName),
              trailing: d.apt.managerId == r.id ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(context, r),
            ),
        ],
      ),
    );
    if (picked == null) return;
    await const PlacesRepo().setManager(actor: d.me, apt: d.apt, userId: picked.id);
    if (mounted) showSnack(context, context.t('saved'));
  }

  Widget _f(TextEditingController c, String label, IconData icon, {bool ltr = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: c,
      textDirection: ltr ? TextDirection.ltr : null,
      decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final cs = Theme.of(context).colorScheme;
    final canChangeManager = d.me.role.rank > UserRole.manager.rank;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
      children: [
        Constrained(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionTitle(context.t('basics')),
              _f(_name, context.t('apt_name'), Icons.home_rounded),
              _f(_floor, context.t('floor'), Icons.stairs_rounded),
              _f(_address, context.t('address'), Icons.place_rounded),
              Row(
                children: [
                  Text(context.t('due_day')),
                  Expanded(
                    child: Slider(
                      value: _due.toDouble(),
                      min: 1,
                      max: 28,
                      divisions: 27,
                      label: '$_due',
                      onChanged: (v) => setState(() => _due = v.round()),
                    ),
                  ),
                  Text('$_due', style: const TextStyle(fontWeight: FontWeight.w700)),
                ],
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.manage_accounts_rounded),
                title: Text(context.t('manager')),
                subtitle: Text(d.manager?.displayName ?? context.t('none')),
                trailing: canChangeManager ? const Icon(Icons.edit_rounded) : null,
                onTap: canChangeManager ? _pickManager : null,
              ),
              SectionTitle(context.t('payment_details')),
              Text(context.t('payment_details_hint'), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              const Gap(8),
              _f(_ipHandle, context.t('instapay_handle'), Icons.flash_on_rounded, ltr: true),
              _f(_ipLink, context.t('instapay_link'), Icons.link_rounded, ltr: true),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _ipInside,
                onChanged: (v) => setState(() => _ipInside = v),
                title: Text(context.t('instapay_inside')),
                subtitle: Text(context.t('instapay_inside_hint')),
              ),
              _f(_walletName, context.t('wallet_name'), Icons.account_balance_wallet_rounded),
              _f(_wallet, context.t('wallet_number'), Icons.dialpad_rounded, ltr: true),
              _f(_ussd, context.t('wallet_ussd'), Icons.tag_rounded, ltr: true),
              Wrap(
                spacing: 6,
                children: [
                  for (final e in PaymentInfo.ussdPresets.entries)
                    ActionChip(
                      label: Text(e.key),
                      onPressed: () => setState(() {
                        _ussd.text = e.value;
                        if (_walletName.text.trim().isEmpty) _walletName.text = e.key;
                      }),
                    ),
                ],
              ),
              Text(context.t('wallet_ussd_hint'), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              const Gap(10),
              _f(_cash, context.t('cash_note'), Icons.payments_rounded),
              Text(context.t('pay_extras'), style: const TextStyle(fontWeight: FontWeight.w700)),
              for (var i = 0; i < _extras.length; i++)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(switch (_extras[i].kind) {
                    'ussd' => Icons.dialpad_rounded,
                    'phone' => Icons.call_rounded,
                    'copy' => Icons.copy_rounded,
                    _ => Icons.link_rounded,
                  }),
                  title: Text(_extras[i].label),
                  subtitle: Text(_extras[i].value, textDirection: TextDirection.ltr, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(icon: const Icon(Icons.delete_outline_rounded), onPressed: () => setState(() => _extras.removeAt(i))),
                  onTap: () async {
                    final e = await editPayMethod(context, _extras[i]);
                    if (e != null) setState(() => _extras[i] = e);
                  },
                ),
              TextButton.icon(
                icon: const Icon(Icons.add_rounded),
                label: Text(context.t('pay_extra_add')),
                onPressed: () async {
                  final e = await editPayMethod(context, null);
                  if (e != null) setState(() => _extras.add(e));
                },
              ),
              SectionTitle(context.t('privacy')),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _shareLedger,
                onChanged: (v) => setState(() => _shareLedger = v),
                title: Text(context.t('share_ledger')),
                subtitle: Text(context.t('share_ledger_hint')),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _seeEachOther,
                onChanged: (v) => setState(() => _seeEachOther = v),
                title: Text(context.t('see_each_other')),
                subtitle: Text(context.t('see_each_other_hint')),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _autoIncome,
                onChanged: (v) => setState(() => _autoIncome = v),
                title: Text(context.t('auto_income')),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _chat,
                onChanged: (v) => setState(() => _chat = v),
                title: Text(context.t('apt_chat_on')),
                subtitle: Text(context.t('apt_chat_on_hint')),
              ),
              Text(context.t('stories_mode'), style: const TextStyle(fontWeight: FontWeight.w700)),
              const Gap(6),
              ChoiceRow<String>(
                values: const ['open', 'approval', 'off'],
                selected: _stories,
                label: (v) => context.t('stories_$v'),
                onChanged: (v) => setState(() => _stories = v),
              ),
              SectionTitle(
                context.t('rules'),
                trailing: IconButton(
                  icon: const Icon(Icons.add_rounded),
                  onPressed: () async {
                    final t = await promptText(context, title: context.t('add_rule'), maxLines: 3);
                    if (t != null && t.isNotEmpty) setState(() => _rules.add(t));
                  },
                ),
              ),
              ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: true,
                // newIndex is already adjusted for the removed item.
                onReorderItem: (o, n) => setState(() => _rules.insert(n, _rules.removeAt(o))),
                children: [
                  for (var i = 0; i < _rules.length; i++)
                    ListTile(
                      key: ValueKey('rule_${i}_${_rules[i].hashCode}'),
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(radius: 13, child: Text('${i + 1}', style: const TextStyle(fontSize: 12))),
                      title: Text(_rules[i]),
                      onTap: () async {
                        final t = await promptText(context, title: context.t('edit'), initial: _rules[i], maxLines: 3);
                        if (t == null) return;
                        setState(() {
                          if (t.isEmpty) {
                            _rules.removeAt(i);
                          } else {
                            _rules[i] = t;
                          }
                        });
                      },
                    ),
                ],
              ),
              const Gap(20),
              FilledButton.icon(
                icon: const Icon(Icons.save_rounded),
                onPressed: _busy ? null : _save,
                label: Text(context.t('save')),
              ),
              const Gap(24),
              if (d.me.role.rank > UserRole.manager.rank)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: cs.error),
                  icon: const Icon(Icons.delete_forever_rounded),
                  label: Text(context.t('delete_apartment')),
                  onPressed: () async {
                    final ok = await confirm(context,
                        title: context.t('delete_apartment_q'), danger: true, okText: context.t('delete'));
                    if (!ok) return;
                    final done = await const PlacesRepo().deleteApartment(d.me, d.apt);
                    if (!context.mounted) return;
                    if (done) {
                      context.go('/');
                    } else {
                      showSnack(context, context.t('apt_not_empty'), error: true);
                    }
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}


/// Add / edit one extra payment method.
Future<PayMethod?> editPayMethod(BuildContext context, PayMethod? m) async {
  final label = TextEditingController(text: m?.label ?? '');
  final value = TextEditingController(text: m?.value ?? '');
  var kind = m?.kind ?? 'link';
  var inside = m?.inside ?? false;
  final r = await showAppSheet<PayMethod>(
    context,
    StatefulBuilder(
      builder: (context, set) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t('pay_extra_add'), style: Theme.of(context).textTheme.titleLarge),
            const Gap(10),
            TextField(controller: label, decoration: InputDecoration(labelText: context.t('pay_extra_label'), helperText: context.t('pay_extra_label_hint'))),
            const Gap(10),
            ChoiceRow<String>(
              values: const ['link', 'ussd', 'phone', 'copy'],
              selected: kind,
              label: (k) => context.t('pay_kind_$k'),
              onChanged: (k) => set(() => kind = k),
            ),
            const Gap(10),
            TextField(
              controller: value,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: context.t('pay_kind_${kind}_value'), helperText: kind == 'ussd' ? context.t('wallet_ussd_hint') : null),
            ),
            if (kind == 'link')
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: inside,
                onChanged: (v) => set(() => inside = v),
                title: Text(context.t('open_inside_default')),
              ),
            const Gap(10),
            FilledButton(
              onPressed: () {
                if (label.text.trim().isEmpty || value.text.trim().isEmpty) return;
                Navigator.pop(
                  context,
                  PayMethod(
                    id: m?.id ?? DateTime.now().millisecondsSinceEpoch.toRadixString(36),
                    label: label.text.trim(),
                    kind: kind,
                    value: value.text.trim(),
                    inside: inside,
                  ),
                );
              },
              child: Text(context.t('save')),
            ),
          ],
        ),
      ),
    ),
    scroll: true,
  );
  WidgetsBinding.instance.addPostFrameCallback((_) {
    label.dispose();
    value.dispose();
  });
  return r;
}
