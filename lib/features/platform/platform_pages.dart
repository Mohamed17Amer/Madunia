import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/firebase/refs.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/router/nav.dart';
import '../../core/services/demo_service.dart';
import '../../core/services/places_repo.dart';
import '../../core/services/platform_repo.dart';
import '../../core/services/users_repo.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/arabic.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/sync_badge.dart';
import '../../core/widgets/ui.dart';
import '../common/apartment_actions.dart';
import '../common/user_admin.dart';

/// Platform owner console: numbers, migration, all apartments.
class PlatformHomePage extends StatefulWidget {
  const PlatformHomePage({super.key});

  @override
  State<PlatformHomePage> createState() => _PlatformHomePageState();
}

class _PlatformHomePageState extends State<PlatformHomePage> {
  static const _repo = PlatformRepo();
  late Future<PlatformStats> _stats = _repo.stats();
  late final _apts = const PlacesRepo().watchApartments();
  late final _blds = const PlacesRepo().watchBuildings();
  /// null = all, '' = without a building, otherwise a building id.
  String? _bFilter;
  bool _migrating = false;
  bool _exporting = false;

  /// Builds the backup first, then asks where to save it (the save needs a
  /// fresh tap on the web).
  Future<void> _export() async {
    setState(() => _exporting = true);
    try {
      final bytes = await _repo.exportJson();
      if (!mounted) return;
      final name = 'madunia-backup-${Dates.ym(DateTime.now())}-${DateTime.now().day}.json';
      await showAppSheet<void>(
        context,
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.backup_rounded, size: 34),
                title: Text(name),
                subtitle: Text('${(bytes.length / 1024).toStringAsFixed(0)} KB'),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.download_rounded),
                label: Text(context.t('save_file')),
                onPressed: () async {
                  try {
                    final out = await FilePicker.saveFile(fileName: name, bytes: bytes);
                    if (out != null && mounted) {
                      Navigator.pop(context);
                      showSnack(context, context.t('file_saved'));
                    }
                  } catch (_) {
                    if (mounted) showSnack(context, context.t('err_generic'), error: true);
                  }
                },
              ),
            ],
          ),
        ),
      );
    } catch (_) {
      if (mounted) showSnack(context, context.t('err_generic'), error: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _migrate() async {
    final ok = await confirm(
      context,
      title: context.t('migrate_q'),
      message: context.t('migrate_msg'),
    );
    if (!ok) return;
    setState(() => _migrating = true);
    try {
      final r = await _repo.migrateLegacy();
      if (!mounted) return;
      showSnack(context, context.tf('migrate_done', {
        'users': r.usersLinked,
        'tpl': r.templatesLinked,
      }));
      setState(() => _stats = _repo.stats());
    } catch (_) {
      if (mounted) showSnack(context, context.t('err_generic'), error: true);
    } finally {
      if (mounted) setState(() => _migrating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: () async => setState(() => _stats = _repo.stats()),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Constrained(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FutureBuilder<PlatformStats>(
                  future: _stats,
                  builder: (context, s) {
                    final st = s.data;
                    return StatGrid(children: [
                      StatTile(
                        label: context.t('users'),
                        value: '${st?.users ?? '…'}',
                        icon: Icons.people_alt_rounded,
                        onTap: () => context.open('/platform/users'),
                      ),
                      StatTile(
                        label: context.t('buildings'),
                        value: '${st?.buildings ?? '…'}',
                        icon: Icons.apartment_rounded,
                        color: const Color(0xFF3B6FB6),
                        onTap: () => context.open('/buildings'),
                      ),
                      StatTile(
                        label: context.t('apartments'),
                        value: '${st?.apartments ?? '…'}',
                        icon: Icons.door_front_door_rounded,
                        color: const Color(0xFF8E4FB5),
                      ),
                      StatTile(
                        label: context.t('total_due_all'),
                        value: st == null ? '…' : Money.format(st.totalOwed),
                        icon: Icons.account_balance_wallet_rounded,
                        color: cs.error,
                      ),
                    ]);
                  },
                ),
                SectionTitle(context.t('tools')),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.person_add_alt_1_rounded),
                        title: Text(context.t('add_building_owner')),
                        onTap: () => context.open('/account/new?role=buildingOwner'),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.groups_rounded),
                        title: Text(context.t('dev_manage')),
                        subtitle: Text(context.t('dev_manage_hint')),
                        onTap: () => context.open('/developers/manage'),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.workspace_premium_rounded),
                        title: Text(context.t('sub_console')),
                        subtitle: Text(context.t('sub_console_hint')),
                        onTap: () => context.open('/platform/subs'),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.celebration_rounded),
                        title: Text(context.t('greet_title_platform')),
                        subtitle: Text(context.t('greet_hint_short')),
                        onTap: () => context.open('/greetings'),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.manage_search_rounded),
                        title: Text(context.t('all_users')),
                        onTap: () => context.open('/platform/users'),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: _migrating
                            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.move_up_rounded),
                        title: Text(context.t('migrate_v1')),
                        subtitle: Text(context.t('migrate_v1_hint')),
                        onTap: _migrating ? null : _migrate,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: _exporting
                            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.backup_rounded),
                        title: Text(context.t('backup_json')),
                        subtitle: Text(context.t('backup_json_hint')),
                        onTap: _exporting ? null : _export,
                      ),
                    ],
                  ),
                ),
                SectionTitle(context.t('apartments')),
                StreamView<List<Apartment>>(
                  stream: _apts,
                  builder: (context, all) {
                    final real = all.where((a) => !a.isDemo).toList();
                    final demos = all.length - real.length;
                    final list = _bFilter == null
                        ? real
                        : real.where((a) => (a.buildingId ?? '') == _bFilter).toList();
                    final hasLegacy = real.any((a) => a.id == Refs.legacyApartmentId);
                    return Column(
                      children: [
                        StreamBuilder<List<Building>>(
                          stream: _blds,
                          builder: (context, bs) => SizedBox(
                            height: 44,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              children: [
                                for (final f in <(String?, String)>[
                                  (null, context.t('f_all')),
                                  ('', context.t('no_building')),
                                  for (final b in bs.data ?? const <Building>[]) (b.id, b.name),
                                ])
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(end: 6),
                                    child: ChoiceChip(
                                      label: Text(f.$2),
                                      selected: _bFilter == f.$1,
                                      onSelected: (_) => setState(() => _bFilter = f.$1),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        if (!hasLegacy)
                          Card(
                            child: ListTile(
                              leading: const Icon(Icons.history_edu_rounded),
                              title: Text(context.t('legacy_apartment')),
                              subtitle: Text(context.t('legacy_apartment_hint')),
                              onTap: () => context.open('/apt/${Refs.legacyApartmentId}'),
                            ),
                          ),
                        if (demos > 0)
                          Card(
                            child: ListTile(
                              leading: const Icon(Icons.auto_awesome_rounded),
                              title: Text(context.tf('demo_count', {'n': demos})),
                              subtitle: Text(context.t('demo_cleanup_hint')),
                              trailing: TextButton(
                                onPressed: () async {
                                  final ok = await confirm(context, title: context.t('demo_cleanup_q'));
                                  if (!ok) return;
                                  final n = await const DemoService().cleanup(everything: true);
                                  if (context.mounted) showSnack(context, context.tf('demo_cleaned', {'n': n}));
                                },
                                child: Text(context.t('delete')),
                              ),
                            ),
                          ),
                        for (final a in list)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Card(
                              child: ListTile(
                                leading: const Icon(Icons.door_front_door_rounded),
                                title: Text(a.name),
                                subtitle: Text(a.buildingId == null ? context.t('no_building') : a.address),
                                trailing: IconButton(
                                  tooltip: context.t('more'),
                                  icon: const Icon(Icons.more_vert_rounded),
                                  onPressed: () {
                                    final me = context.read<SessionCubit>().state.user;
                                    if (me != null) showApartmentActions(context, me: me, apt: a);
                                  },
                                ),
                                onTap: () => context.open('/apt/${a.id}'),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// All users with search, role and apartment.
class AllUsersPage extends StatefulWidget {
  const AllUsersPage({super.key});

  @override
  State<AllUsersPage> createState() => _AllUsersPageState();
}

class _AllUsersPageState extends State<AllUsersPage> {
  late final _stream = const UsersRepo().watchAll();
  String _q = '';
  UserRole? _role;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final me = context.watch<SessionCubit>().state.user;
    return Scaffold(
      appBar: AppBar(title: Text(context.t('all_users')), actions: const [ShotButton()]),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add_user_any',
        onPressed: () => context.open('/account/new?role=resident'),
        child: const Icon(Icons.person_add_rounded),
      ),
      body: StreamView<List<AppUser>>(
        stream: _stream,
        builder: (context, all) {
          final q = Arabic.normalize(_q);
          final list = all.where((u) {
            if (u.isDemo) return false;
            if (_role != null && u.role != _role) return false;
            if (q.isEmpty) return true;
            return Arabic.normalize('${u.uniqueName} ${u.fullName} ${u.phoneNumber}').contains(q);
          }).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Constrained(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      onChanged: (v) => setState(() => _q = v),
                      decoration: InputDecoration(
                        hintText: context.t('search_users'),
                        prefixIcon: const Icon(Icons.search_rounded),
                      ),
                    ),
                    const Gap(8),
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: Text(context.t('f_all')),
                          selected: _role == null,
                          onSelected: (_) => setState(() => _role = null),
                        ),
                        for (final r in UserRole.values)
                          ChoiceChip(
                            label: Text(Labels.role(context, r)),
                            selected: _role == r,
                            onSelected: (_) => setState(() => _role = r),
                          ),
                      ],
                    ),
                    const Gap(8),
                    Text(context.tf('n_users', {'n': list.length})),
                    const Gap(8),
                    for (final u in list)
                      ItemActions(
                        shotName: 'user',
                        copyText: () => [u.displayName, if (u.phoneNumber.isNotEmpty) u.phoneNumber].join('\n'),
                        onEdit: () => context.open('/account/${u.id}'),
                        onDelete: me != null && canDeleteUser(me, u)
                            ? () => showDeleteUserFlow(context, me: me, target: u)
                            : null,
                        child: Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          leading: Avatar(text: u.initials, color: u.avatarColor, userId: u.id, photoRev: u.photoRev, size: 38),
                          title: Row(
                            children: [
                              Flexible(child: Text(u.displayName, overflow: TextOverflow.ellipsis)),
                              const SizedBox(width: 4),
                              SyncBadge(userId: u.id, size: 14),
                            ],
                          ),
                          subtitle: Text([
                            '@${u.uniqueName}',
                            Labels.role(context, u.role),
                            if (u.apartmentId != null) '${context.t('apartment')}: ${u.apartmentId}',
                            if (!u.active) context.t('inactive'),
                          ].join(' · ')),
                          trailing: MoneyText(u.netDue > 0 ? u.netDue : 0, colored: true,
                              style: TextStyle(fontSize: 13, color: cs.onSurface)),
                          onTap: () => context.open('/account/${u.id}'),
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
