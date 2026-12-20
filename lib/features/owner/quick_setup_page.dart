import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/router/nav.dart';
import '../../core/services/places_repo.dart';
import '../../core/services/setup_service.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/celebration.dart';
import '../../core/widgets/sync_badge.dart';
import '../../core/widgets/ui.dart';
import '../common/user_picker.dart';

/// Building → apartments → people (with who manages each apartment) on ONE
/// screen, saved in one go. No jumping between pages, nothing waits for the
/// network: the whole thing is a single batch that syncs by itself.
class QuickSetupPage extends StatefulWidget {
  final String? buildingId;
  const QuickSetupPage({super.key, this.buildingId});

  @override
  State<QuickSetupPage> createState() => _QuickSetupPageState();
}

class _PersonRow {
  final name = TextEditingController();
  final phone = TextEditingController();
  SetupRole role = SetupRole.resident;
  AppUser? existing;
  _PersonRow({this.existing});
  void dispose() {
    name.dispose();
    phone.dispose();
  }
}

class _AptRow {
  final name = TextEditingController();
  final floor = TextEditingController();
  final people = <_PersonRow>[];
  bool open = true;
  _AptRow(String n, [String f = '']) {
    name.text = n;
    floor.text = f;
  }
  void dispose() {
    name.dispose();
    floor.dispose();
    for (final p in people) {
      p.dispose();
    }
  }
}

class _QuickSetupPageState extends State<QuickSetupPage> {
  static const _places = PlacesRepo();
  late String? _buildingId = widget.buildingId;
  bool _newBuilding = false;
  final _bName = TextEditingController();
  final _bAddress = TextEditingController();
  String _bKind = 'building';
  final _apts = <_AptRow>[];
  bool _busy = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_apts.isEmpty) _apts.add(_AptRow('${context.t('apt_word')} 1'));
  }

  /// Controllers are released after the frame that removed their fields.
  void _later(void Function() dispose) => WidgetsBinding.instance.addPostFrameCallback((_) => dispose());

  @override
  void dispose() {
    _bName.dispose();
    _bAddress.dispose();
    for (final a in _apts) {
      a.dispose();
    }
    super.dispose();
  }

  Future<void> _addMany() async {
    final count = TextEditingController(text: '5');
    final start = TextEditingController(text: '${_apts.length + 1}');
    final prefix = TextEditingController(text: context.t('apt_word'));
    final ok = await showAppSheet<bool>(
      context,
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t('qs_add_many'), style: Theme.of(context).textTheme.titleLarge),
            const Gap(10),
            Row(
              children: [
                Expanded(child: TextField(controller: count, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: context.t('qs_count')))),
                const Gap(8),
                Expanded(child: TextField(controller: start, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: context.t('qs_start_no')))),
              ],
            ),
            const Gap(8),
            TextField(controller: prefix, decoration: InputDecoration(labelText: context.t('qs_prefix'), helperText: context.t('qs_prefix_hint'))),
            const Gap(12),
            Builder(builder: (ctx) => FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(context.t('add')))),
          ],
        ),
      ),
      scroll: true,
    );
    if (ok != true || !mounted) return;
    final n = (int.tryParse(count.text) ?? 0).clamp(0, 200);
    final s = int.tryParse(start.text) ?? 1;
    setState(() {
      // a lone empty first apartment gets replaced
      if (_apts.length == 1 && _apts.first.people.isEmpty && _apts.first.name.text == '${context.t('apt_word')} 1') {
        final first = _apts.removeAt(0);
        _later(first.dispose);
      }
      for (var i = 0; i < n; i++) {
        _apts.add(_AptRow('${prefix.text.trim()} ${s + i}'.trim())..open = false);
      }
    });
    _later(() {
      for (final c in [count, start, prefix]) {
        c.dispose();
      }
    });
  }

  Future<void> _addExisting(_AptRow a) async {
    final u = await pickExistingUser(
      context,
      title: context.t('add_existing_person'),
      where: (u) => !u.isPlatformOwner && !a.people.any((p) => p.existing?.id == u.id),
    );
    if (u == null) return;
    setState(() => a.people.add(_PersonRow(existing: u)));
  }

  void _setRole(_AptRow a, _PersonRow p, SetupRole r) {
    setState(() {
      // one manager per apartment: picking a new one makes the old one a resident
      if (r.isManager) {
        for (final o in a.people) {
          if (o != p && o.role.isManager) o.role = SetupRole.resident;
        }
      }
      p.role = r;
    });
  }

  Future<void> _save(AppUser me) async {
    if (_newBuilding || _buildingId == null) {
      if (_bName.text.trim().isEmpty) {
        setState(() => _error = context.t('qs_need_building'));
        return;
      }
    }
    if (_apts.every((a) => a.name.text.trim().isEmpty)) {
      setState(() => _error = context.t('qs_need_apt'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await const SetupService().apply(
        actor: me,
        building: (_newBuilding || _buildingId == null)
            ? SetupBuilding(name: _bName.text, kind: _bKind, address: _bAddress.text)
            : SetupBuilding(id: _buildingId),
        apartments: [
          for (final a in _apts)
            SetupApartment(
              name: a.name.text,
              floor: a.floor.text,
              people: [
                for (final p in a.people)
                  SetupPerson(name: p.name.text, phone: p.phone.text, role: p.role, existing: p.existing),
              ],
            ),
        ],
      );
      if (!mounted) return;
      celebrate(context, context.tf('qs_done', {'a': r.apartmentIds.length, 'p': r.people.length}));
      await _showResult(r);
      if (mounted) context.swap('/building/${r.buildingId}');
    } catch (_) {
      if (mounted) setState(() => _error = context.t('err_generic'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showResult(SetupResult r) async {
    final fresh = r.people.where((p) => p.isNew).toList();
    String line(CreatedPerson p) => '${p.name} (${p.apartment}) — ${context.t('username')}: ${p.username}';
    final all = fresh.map(line).join('\n');
    await showAppSheet<void>(
      context,
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t('qs_result_title'), style: Theme.of(context).textTheme.titleLarge),
            const Gap(4),
            Text(context.t(r.synced ? 'qs_synced' : 'qs_offline'), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const Gap(10),
            if (fresh.isEmpty) Text(context.t('qs_no_new_people')),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.45),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final p in fresh)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(p.role.isManager ? Icons.manage_accounts_rounded : Icons.person_rounded),
                      title: Text('${p.name} · ${p.apartment}'),
                      subtitle: Row(
                        children: [
                          Text('@${p.username}', textDirection: TextDirection.ltr),
                          const Gap(6),
                          SyncBadge(userId: p.id, size: 14),
                        ],
                      ),
                      trailing: p.phone.isEmpty
                          ? IconButton(icon: const Icon(Icons.copy_rounded), onPressed: () => Launch.copy(p.username))
                          : IconButton(
                              tooltip: 'WhatsApp',
                              icon: const Icon(Icons.chat_rounded),
                              onPressed: () => Launch.whatsapp(p.phone, context.tf('qs_wa_msg', {'name': p.name, 'user': p.username})),
                            ),
                    ),
                ],
              ),
            ),
            if (fresh.isNotEmpty) ...[
              const Gap(8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.copy_all_rounded),
                      label: Text(context.t('copy_all')),
                      onPressed: () async {
                        await Launch.copy(all);
                        if (mounted) showSnack(context, context.t('copied'));
                      },
                    ),
                  ),
                  const Gap(8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      icon: const Icon(Icons.share_rounded),
                      label: Text(context.t('share')),
                      onPressed: () => Launch.whatsappShare(all),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    if (me == null) return const Scaffold(body: LoadingView());
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(context.t('quick_setup'))),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FormErrorBanner(_error),
              FilledButton.icon(
                icon: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.check_rounded),
                label: Text(context.tf('qs_save', {'n': _apts.where((a) => a.name.text.trim().isNotEmpty).length})),
                onPressed: _busy ? null : () => _save(me),
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Constrained(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.t('qs_intro'), style: TextStyle(color: cs.onSurfaceVariant)),
                SectionTitle(context.t('qs_step_building')),
                StreamBuilder<List<Building>>(
                  stream: _places.watchBuildings(ownerId: me.isPlatformOwner ? null : me.id),
                  builder: (context, snap) {
                    final list = snap.data ?? const <Building>[];
                    if (list.isEmpty && !_newBuilding) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted && !_newBuilding && snap.hasData) setState(() => _newBuilding = true);
                      });
                    }
                    return Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final b in list)
                          ChoiceChip(
                            avatar: Icon(b.isCompound ? Icons.holiday_village_rounded : Icons.apartment_rounded, size: 18),
                            label: Text(b.name),
                            selected: !_newBuilding && _buildingId == b.id,
                            onSelected: (_) => setState(() {
                              _buildingId = b.id;
                              _newBuilding = false;
                            }),
                          ),
                        ChoiceChip(
                          avatar: const Icon(Icons.add_business_rounded, size: 18),
                          label: Text(context.t('qs_new_building')),
                          selected: _newBuilding || (list.isEmpty && _buildingId == null),
                          onSelected: (_) => setState(() => _newBuilding = true),
                        ),
                      ],
                    );
                  },
                ),
                if (_newBuilding || _buildingId == null) ...[
                  const Gap(10),
                  ChoiceRow<String>(
                    values: const ['building', 'compound'],
                    selected: _bKind,
                    label: (k) => context.t(k),
                    onChanged: (k) => setState(() => _bKind = k),
                  ),
                  const Gap(8),
                  TextField(controller: _bName, decoration: InputDecoration(labelText: context.t('name'))),
                  const Gap(8),
                  TextField(controller: _bAddress, decoration: InputDecoration(labelText: context.t('address'))),
                ],
                SectionTitle(context.t('qs_step_apts')),
                for (var i = 0; i < _apts.length; i++) _aptCard(i, cs),
                const Gap(6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.add_home_rounded),
                        label: Text(context.t('add_apartment')),
                        onPressed: () => setState(() {
                          for (final a in _apts) {
                            a.open = false;
                          }
                          _apts.add(_AptRow('${context.t('apt_word')} ${_apts.length + 1}'));
                        }),
                      ),
                    ),
                    const Gap(8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.library_add_rounded),
                        label: Text(context.t('qs_add_many')),
                        onPressed: _addMany,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _aptCard(int i, ColorScheme cs) {
    final a = _apts[i];
    final mgr = a.people.where((p) => p.role.isManager).firstOrNull;
    final mgrName = mgr == null ? null : (mgr.existing?.displayName ?? mgr.name.text);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            leading: CircleAvatar(backgroundColor: cs.secondaryContainer, child: const Icon(Icons.door_front_door_rounded)),
            title: Text(a.name.text.isEmpty ? context.t('apt_name_hint') : a.name.text, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text([
              context.tf('n_residents', {'n': a.people.length}),
              '${context.t('manager')}: ${(mgrName == null || mgrName.isEmpty) ? context.t('none') : mgrName}',
            ].join(' · ')),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: context.t('delete'),
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () {
                    final gone = _apts[i];
                    setState(() => _apts.removeAt(i));
                    _later(gone.dispose);
                  },
                ),
                Icon(a.open ? Icons.expand_less_rounded : Icons.expand_more_rounded),
              ],
            ),
            onTap: () => setState(() => a.open = !a.open),
          ),
          if (a.open)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: a.name,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(labelText: context.t('apt_name_hint'), isDense: true),
                        ),
                      ),
                      const Gap(8),
                      Expanded(child: TextField(controller: a.floor, decoration: InputDecoration(labelText: context.t('floor'), isDense: true))),
                    ],
                  ),
                  const Gap(8),
                  for (final p in a.people) _personRow(a, p, cs),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        avatar: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                        label: Text(context.t('qs_add_person')),
                        onPressed: () => setState(() => a.people.add(_PersonRow())),
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.manage_accounts_rounded, size: 18),
                        label: Text(context.t('qs_add_manager')),
                        onPressed: () {
                          final p = _PersonRow();
                          setState(() => a.people.add(p));
                          _setRole(a, p, SetupRole.manager);
                        },
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.person_search_rounded, size: 18),
                        label: Text(context.t('add_existing_person')),
                        onPressed: () => _addExisting(a),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _personRow(_AptRow a, _PersonRow p, ColorScheme cs) {
    final ex = p.existing;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: p.role.isManager ? cs.primaryContainer.withValues(alpha: 0.45) : cs.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: ex != null
                    ? Text('${ex.displayName}  @${ex.uniqueName}', style: const TextStyle(fontWeight: FontWeight.w700))
                    : TextField(
                        controller: p.name,
                        autofocus: p.name.text.isEmpty,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(labelText: context.t('full_name'), isDense: true),
                      ),
              ),
              IconButton(
                icon: const Icon(Icons.remove_circle_outline_rounded),
                onPressed: () {
                  setState(() => a.people.remove(p));
                  _later(p.dispose);
                },
              ),
            ],
          ),
          if (ex == null) ...[
            const Gap(6),
            TextField(
              controller: p.phone,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: context.t('phone_optional'), isDense: true),
            ),
          ],
          const Gap(6),
          Wrap(
            spacing: 6,
            children: [
              for (final r in SetupRole.values)
                ChoiceChip(
                  label: Text(context.t('qs_role_${r.name}')),
                  selected: p.role == r,
                  onSelected: (_) => _setRole(a, p, r),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
