import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/router/nav.dart';
import '../../core/services/places_repo.dart';
import '../../core/services/setup_service.dart';
import '../../core/services/users_repo.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/celebration.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../common/apartment_actions.dart';
import '../common/user_picker.dart';

const _places = PlacesRepo();

/// Building owner home: my buildings / compounds. Platform owner sees all.
class BuildingsPage extends StatelessWidget {
  final bool embedded;
  const BuildingsPage({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    if (me == null) return const LoadingView();
    final body = _BuildingsList(me: me);
    if (embedded) return body;
    return Scaffold(appBar: AppBar(title: Text(context.t('buildings')), actions: const [ShotButton()]), body: body);
  }
}

class _BuildingsList extends StatefulWidget {
  final AppUser me;
  const _BuildingsList({required this.me});

  @override
  State<_BuildingsList> createState() => _BuildingsListState();
}

class _BuildingsListState extends State<_BuildingsList> {
  late final _stream = _places.watchBuildings(ownerId: widget.me.isPlatformOwner ? null : widget.me.id);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FloatingActionButton.small(
            heroTag: 'add_building',
            tooltip: context.t('add_building'),
            onPressed: () => showBuildingEditor(context, widget.me),
            child: const Icon(Icons.add_business_rounded),
          ),
          const SizedBox(height: 10),
          FloatingActionButton.extended(
            heroTag: 'quick_setup',
            icon: const Icon(Icons.bolt_rounded),
            label: Text(context.t('quick_setup')),
            onPressed: () => context.open('/quick-setup'),
          ),
        ],
      ),
      body: StreamView<List<Building>>(
        stream: _stream,
        builder: (context, list) {
          if (list.isEmpty) {
            return EmptyState(
              icon: Icons.apartment_rounded,
              title: context.t('no_buildings'),
              message: context.t('no_buildings_hint'),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Constrained(
                child: Column(
                  children: [
                    for (final b in list)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: cs.primaryContainer,
                              child: Icon(b.isCompound ? Icons.holiday_village_rounded : Icons.apartment_rounded),
                            ),
                            title: Text(b.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text([
                              context.t(b.isCompound ? 'compound' : 'building'),
                              if (b.address.isNotEmpty) b.address,
                            ].join(' · ')),
                            trailing: IconButton.filledTonal(
                              tooltip: context.t('ba_title'),
                              icon: const Icon(Icons.admin_panel_settings_rounded),
                              onPressed: () => context.open('/building/${b.id}/manage'),
                            ),
                            onTap: () => context.open('/building/${b.id}'),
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

/// One building: its apartments with quick numbers.
class BuildingPage extends StatelessWidget {
  final String buildingId;
  const BuildingPage({super.key, required this.buildingId});

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    return StreamBuilder<Building?>(
      stream: _places.watchBuilding(buildingId),
      builder: (context, snap) {
        final b = snap.data;
        return Scaffold(
          appBar: AppBar(
            title: Text(b?.name ?? context.t('building')),
            actions: [
              if (b != null && me != null) ...[
                if (me.isPlatformOwner || b.ownerId == me.id)
                  IconButton(
                    tooltip: context.t('ba_title'),
                    icon: const Icon(Icons.admin_panel_settings_rounded),
                    onPressed: () => context.open('/building/${b.id}/manage'),
                  ),
                IconButton(
                  tooltip: context.t('quick_setup'),
                  icon: const Icon(Icons.bolt_rounded),
                  onPressed: () => context.open('/quick-setup?b=${b.id}'),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_rounded),
                  onPressed: () => showBuildingEditor(context, me, edit: b),
                ),
              ],
              const ShotButton(),
            ],
          ),
          floatingActionButton: b == null || me == null
              ? null
              : FloatingActionButton.extended(
                  heroTag: 'add_apt',
                  icon: const Icon(Icons.add_home_rounded),
                  label: Text(context.t('add_apartment')),
                  onPressed: () => showApartmentCreator(context, me, b),
                ),
          body: snap.connectionState == ConnectionState.waiting
              ? const LoadingView()
              : b == null
                  ? EmptyState(icon: Icons.search_off_rounded, title: context.t('not_found'))
                  : (me == null ||
                          !(me.isPlatformOwner || me.buildingIds.contains(b.id) || b.ownerId == me.id))
                      ? EmptyState(icon: Icons.lock_rounded, title: context.t('no_access'))
                      : _Apartments(building: b),
        );
      },
    );
  }
}

class _Apartments extends StatefulWidget {
  final Building building;
  const _Apartments({required this.building});

  @override
  State<_Apartments> createState() => _ApartmentsState();
}

class _ApartmentsState extends State<_Apartments> {
  late final _stream = _places.watchApartments(buildingId: widget.building.id);

  @override
  Widget build(BuildContext context) {
    return StreamView<List<Apartment>>(
      stream: _stream,
      builder: (context, list) {
        if (list.isEmpty) {
          return EmptyState(icon: Icons.home_work_outlined, title: context.t('no_apartments'));
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            Constrained(
              child: Column(
                children: [
                  for (final a in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _AptCard(apt: a),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _AptCard extends StatelessWidget {
  final Apartment apt;
  const _AptCard({required this.apt});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return StreamBuilder<List<AppUser>>(
      stream: const UsersRepo().watchApartment(apt.id),
      builder: (context, snap) {
        final rs = snap.data ?? const <AppUser>[];
        final owed = rs.fold(0.0, (s, r) => s + (r.netDue > 0 ? r.netDue : 0));
        AppUser? mgr;
        for (final r in rs) {
          if (r.id == apt.managerId) mgr = r;
        }
        return Card(
          child: ListTile(
            leading: CircleAvatar(backgroundColor: cs.secondaryContainer, child: const Icon(Icons.door_front_door_rounded)),
            title: Text(apt.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text([
              context.tf('n_residents', {'n': rs.length}),
              '${context.t('manager')}: ${mgr?.displayName ?? context.t('none')}',
            ].join(' · ')),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    MoneyText(owed, colored: true),
                    Text(context.t('due'), style: const TextStyle(fontSize: 11)),
                  ],
                ),
                IconButton(
                  tooltip: context.t('more'),
                  icon: const Icon(Icons.more_vert_rounded),
                  onPressed: () {
                    final me = context.read<SessionCubit>().state.user;
                    if (me != null) {
                      showApartmentActions(context, me: me, apt: apt, managerName: mgr?.displayName);
                    }
                  },
                ),
              ],
            ),
            onTap: () => context.open('/apt/${apt.id}'),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------

Future<void> showBuildingEditor(BuildContext context, AppUser me, {Building? edit}) =>
    showAppSheet<void>(context, _BuildingEditor(me: me, edit: edit));

class _BuildingEditor extends StatefulWidget {
  final AppUser me;
  final Building? edit;
  const _BuildingEditor({required this.me, this.edit});

  @override
  State<_BuildingEditor> createState() => _BuildingEditorState();
}

class _BuildingEditorState extends State<_BuildingEditor> {
  late final _name = TextEditingController(text: widget.edit?.name ?? '');
  late final _address = TextEditingController(text: widget.edit?.address ?? '');
  late final _notes = TextEditingController(text: widget.edit?.notes ?? '');
  late String _kind = widget.edit?.kind ?? 'building';
  late String? _ownerId = widget.edit?.ownerId ?? (widget.me.isPlatformOwner ? null : widget.me.id);
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.t(widget.edit == null ? 'add_building' : 'edit_building'),
              style: Theme.of(context).textTheme.titleLarge),
          const Gap(12),
          ChoiceRow<String>(
            values: const ['building', 'compound'],
            selected: _kind,
            label: (k) => context.t(k),
            onChanged: (k) => setState(() => _kind = k),
          ),
          const Gap(10),
          TextField(controller: _name, decoration: InputDecoration(labelText: context.t('name'))),
          const Gap(10),
          TextField(controller: _address, decoration: InputDecoration(labelText: context.t('address'))),
          const Gap(10),
          TextField(controller: _notes, maxLines: 2, decoration: InputDecoration(labelText: context.t('note_optional'))),
          if (widget.me.isPlatformOwner) ...[
            const Gap(12),
            Text(context.t('building_owner'), style: const TextStyle(fontWeight: FontWeight.w700)),
            const Gap(6),
            StreamBuilder<List<AppUser>>(
              stream: const UsersRepo().watchByRole(UserRole.buildingOwner),
              builder: (context, snap) {
                final owners = [widget.me, ...(snap.data ?? const <AppUser>[])];
                return Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final o in owners)
                      ChoiceChip(
                        label: Text(o.id == widget.me.id ? context.t('me') : o.displayName),
                        selected: _ownerId == o.id,
                        onSelected: (_) => setState(() => _ownerId = o.id),
                      ),
                    // A new owner is created right here, no need to leave the form.
                    ActionChip(
                      avatar: const Icon(Icons.person_add_rounded, size: 18),
                      label: Text(context.t('new_owner')),
                      onPressed: () async {
                        final r = await createPersonInline(context, title: context.t('new_owner'), role: UserRole.buildingOwner);
                        if (r != null) setState(() => _ownerId = r.$1);
                      },
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.person_search_rounded, size: 18),
                      label: Text(context.t('add_existing_person')),
                      onPressed: () async {
                        final u = await pickExistingUser(context, title: context.t('building_owner'), where: (u) => !u.isPlatformOwner);
                        if (u == null) return;
                        if (!u.isBuildingOwner) await const UsersRepo().update(u.id, {'role': UserRole.buildingOwner.key});
                        setState(() => _ownerId = u.id);
                      },
                    ),
                  ],
                );
              },
            ),
          ],
          const Gap(16),
          FilledButton(
            onPressed: _busy || _ownerId == null
                ? null
                : () async {
                    if (_name.text.trim().isEmpty) return;
                    setState(() => _busy = true);
                    await _places.saveBuilding(
                      id: widget.edit?.id,
                      name: _name.text,
                      kind: _kind,
                      address: _address.text,
                      ownerId: _ownerId!,
                      notes: _notes.text,
                    );
                    if (context.mounted) Navigator.pop(context);
                  },
            child: Text(context.t('save')),
          ),
          if (widget.edit != null)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: cs.error),
              icon: const Icon(Icons.delete_outline_rounded),
              label: Text(context.t('delete')),
              onPressed: () async {
                final ok = await confirm(context,
                    title: context.t('delete_building_q'), danger: true, okText: context.t('delete'));
                if (!ok) return;
                final done = await _places.deleteBuilding(widget.edit!);
                if (!context.mounted) return;
                if (done) {
                  Navigator.pop(context);
                  context.go('/');
                } else {
                  showSnack(context, context.t('building_not_empty'), error: true);
                }
              },
            ),
        ],
      ),
    );
  }
}

/// New apartment inside a building + optional first manager account.
Future<void> showApartmentCreator(BuildContext context, AppUser me, Building b) =>
    showAppSheet<void>(context, _AptCreator(me: me, building: b));

class _AptCreator extends StatefulWidget {
  final AppUser me;
  final Building building;
  const _AptCreator({required this.me, required this.building});

  @override
  State<_AptCreator> createState() => _AptCreatorState();
}

class _AptCreatorState extends State<_AptCreator> {
  final _name = TextEditingController();
  final _floor = TextEditingController();
  final _managerName = TextEditingController();
  final _managerPhone = TextEditingController();
  final _resident = TextEditingController();
  /// none | existing | new
  String _mgrMode = 'none';
  AppUser? _existingMgr;
  bool _mgrLives = true;
  final List<String> _residents = [];
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _floor, _managerName, _managerPhone, _resident]) {
      c.dispose();
    }
    super.dispose();
  }

  void _addResident() {
    final n = _resident.text.trim();
    if (n.isEmpty) return;
    setState(() {
      _residents.add(n);
      _resident.clear();
    });
  }

  Future<void> _create() async {
    if (_name.text.trim().isEmpty || (_mgrMode == 'new' && _managerName.text.trim().isEmpty)) {
      setState(() => _error = context.t('v_required'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // One batch (apartment + manager + residents): never waits for the
      // network between steps, so a weak connection can't freeze the form.
      final mgrRole = _mgrLives ? SetupRole.manager : SetupRole.managerAway;
      final r = await const SetupService().apply(
        actor: widget.me,
        building: SetupBuilding(id: widget.building.id, address: widget.building.address),
        apartments: [
          SetupApartment(
            name: _name.text,
            floor: _floor.text,
            people: [
              if (_mgrMode == 'existing' && _existingMgr != null) SetupPerson(existing: _existingMgr, role: mgrRole),
              if (_mgrMode == 'new') SetupPerson(name: _managerName.text, phone: _managerPhone.text, role: mgrRole),
              for (final n in _residents) SetupPerson(name: n),
            ],
          ),
        ],
      );
      if (!mounted) return;
      final fresh = r.people.where((p) => p.isNew).toList();
      if (r.people.isNotEmpty) {
        celebrate(context, context.tf('apt_created_people', {'n': r.people.length}));
      }
      if (fresh.isNotEmpty) {
        await Launch.copy(fresh.map((p) => '${p.name}: ${p.username}').join('\n'));
        if (mounted) showSnack(context, context.t('qs_usernames_copied'));
      }
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) setState(() => _error = context.t('err_generic'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(context.t('add_apartment'), style: Theme.of(context).textTheme.titleLarge),
        const Gap(12),
        TextField(controller: _name, decoration: InputDecoration(labelText: context.t('apt_name_hint'))),
        const Gap(10),
        TextField(controller: _floor, decoration: InputDecoration(labelText: context.t('floor'))),
        SectionTitle(context.t('first_manager')),
        ChoiceRow<String>(
          values: const ['none', 'existing', 'new'],
          selected: _mgrMode,
          label: (v) => context.t('mgr_pick_$v'),
          onChanged: (v) => setState(() => _mgrMode = v),
        ),
        if (_mgrMode == 'existing') ...[
          const Gap(8),
          OutlinedButton.icon(
            icon: const Icon(Icons.person_search_rounded),
            label: Text(_existingMgr?.displayName ?? context.t('add_existing_person')),
            onPressed: () async {
              final u = await pickExistingUser(context, title: context.t('first_manager'), where: (u) => !u.isBuildingOwner);
              if (u != null) setState(() => _existingMgr = u);
            },
          ),
        ],
        if (_mgrMode == 'new') ...[
          const Gap(8),
          TextField(controller: _managerName, decoration: InputDecoration(labelText: context.t('full_name'))),
          const Gap(8),
          TextField(
            controller: _managerPhone,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: context.t('phone_optional'), helperText: context.t('username_auto_hint')),
          ),
        ],
        if (_mgrMode != 'none')
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _mgrLives,
            onChanged: (v) => setState(() => _mgrLives = v),
            title: Text(context.t(_mgrLives ? 'mgr_and_resident' : 'mgr_only')),
            subtitle: Text(context.t(_mgrLives ? 'mgr_and_resident_hint' : 'mgr_only_hint')),
          ),
        SectionTitle(context.t('apt_residents_now')),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _resident,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addResident(),
                decoration: InputDecoration(labelText: context.t('full_name'), helperText: context.t('username_auto_hint')),
              ),
            ),
            IconButton.filledTonal(icon: const Icon(Icons.add_rounded), onPressed: _addResident),
          ],
        ),
        Wrap(
          spacing: 6,
          children: [
            for (final n in _residents) InputChip(label: Text(n), onDeleted: () => setState(() => _residents.remove(n))),
          ],
        ),
        const Gap(16),
        FormErrorBanner(_error),
        FilledButton(onPressed: _busy ? null : _create, child: Text(context.t('create'))),
      ],
    ),
  );
}
