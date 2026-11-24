import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/firebase/refs.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/services/places_repo.dart';
import '../../core/services/platform_repo.dart';
import '../../core/services/users_repo.dart';
import '../../core/utils/arabic.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/ui.dart';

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
  bool _migrating = false;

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
                        onTap: () => context.push('/platform/users'),
                      ),
                      StatTile(
                        label: context.t('buildings'),
                        value: '${st?.buildings ?? '…'}',
                        icon: Icons.apartment_rounded,
                        color: const Color(0xFF3B6FB6),
                        onTap: () => context.push('/buildings'),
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
                        onTap: () => context.push('/account/new?role=buildingOwner'),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.manage_search_rounded),
                        title: Text(context.t('all_users')),
                        onTap: () => context.push('/platform/users'),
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
                    ],
                  ),
                ),
                SectionTitle(context.t('apartments')),
                StreamView<List<Apartment>>(
                  stream: _apts,
                  builder: (context, list) {
                    final hasLegacy = list.any((a) => a.id == Refs.legacyApartmentId);
                    return Column(
                      children: [
                        if (!hasLegacy)
                          Card(
                            child: ListTile(
                              leading: const Icon(Icons.history_edu_rounded),
                              title: Text(context.t('legacy_apartment')),
                              subtitle: Text(context.t('legacy_apartment_hint')),
                              onTap: () => context.push('/apt/${Refs.legacyApartmentId}'),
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
                                trailing: const Icon(Icons.chevron_left_rounded),
                                onTap: () => context.push('/apt/${a.id}'),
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
    return Scaffold(
      appBar: AppBar(title: Text(context.t('all_users'))),
      floatingActionButton: FloatingActionButton(
        heroTag: 'add_user_any',
        onPressed: () => context.push('/account/new?role=resident'),
        child: const Icon(Icons.person_add_rounded),
      ),
      body: StreamView<List<AppUser>>(
        stream: _stream,
        builder: (context, all) {
          final q = Arabic.normalize(_q);
          final list = all.where((u) {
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
                      Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          leading: Avatar(text: u.initials, color: u.avatarColor, size: 38),
                          title: Text(u.displayName),
                          subtitle: Text([
                            '@${u.uniqueName}',
                            Labels.role(context, u.role),
                            if (u.apartmentId != null) '${context.t('apartment')}: ${u.apartmentId}',
                            if (!u.active) context.t('inactive'),
                          ].join(' · ')),
                          trailing: MoneyText(u.netDue > 0 ? u.netDue : 0, colored: true,
                              style: TextStyle(fontSize: 13, color: cs.onSurface)),
                          onTap: () => context.push('/account/${u.id}'),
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
