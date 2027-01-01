import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/app_user.dart';
import '../../core/router/nav.dart';
import '../../core/services/places_repo.dart';
import '../../core/utils/arabic.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/sync_badge.dart';
import '../../core/widgets/ui.dart';
import '../common/apt_loader.dart';
import '../common/user_admin.dart';
import '../common/user_picker.dart';

class ResidentsPage extends StatelessWidget {
  final String aptId;
  final bool embedded;
  const ResidentsPage({super.key, required this.aptId, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    final body = AptLoader(
      aptId: aptId,
      requirePerm: AppPerm.residents,
      builder: (context, d) => _List(data: d),
    );
    if (embedded) return body;
    return Scaffold(appBar: AppBar(title: Text(context.t('residents')), actions: const [ShotButton()]), body: body);
  }
}

class _List extends StatefulWidget {
  final AptData data;
  const _List({required this.data});

  @override
  State<_List> createState() => _ListState();
}

class _ListState extends State<_List> {
  String _q = '';
  bool _onlyDue = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final q = Arabic.normalize(_q);
    final list = d.residents.where((r) {
      if (_onlyDue && r.netDue <= 0.009) return false;
      if (q.isEmpty) return true;
      return Arabic.normalize('${r.displayName} ${r.uniqueName} ${r.roomLabel} ${r.phoneNumber}')
          .contains(q);
    }).toList();

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add_resident',
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: Text(context.t('add_resident')),
        onPressed: () => showAddResidentChoice(context, me: d.me, apt: d.apt),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          Constrained(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  onChanged: (v) => setState(() => _q = v),
                  decoration: InputDecoration(
                    hintText: context.t('search_residents'),
                    prefixIcon: const Icon(Icons.search_rounded),
                  ),
                ),
                const Gap(8),
                Row(
                  children: [
                    FilterChip(
                      label: Text(context.t('only_due')),
                      selected: _onlyDue,
                      onSelected: (v) => setState(() => _onlyDue = v),
                    ),
                    const Spacer(),
                    Text(context.tf('n_residents', {'n': list.length})),
                  ],
                ),
                const Gap(8),
                if (list.isEmpty)
                  EmptyState(icon: Icons.group_off_rounded, title: context.t('no_residents')),
                for (final r in list)
                  ItemActions(
                    shotName: 'resident',
                    copyText: () => [
                      r.displayName,
                      if (r.phoneNumber.isNotEmpty) r.phoneNumber,
                      if (r.roomLabel.isNotEmpty) r.roomLabel,
                      '${context.t('statement_net')}: ${Money.format(r.netDue > 0 ? r.netDue : 0)}',
                    ].join('\n'),
                    onEdit: d.can(AppPerm.residents) ? () => context.open('/apt/${d.apt.id}/resident/${r.id}/edit') : null,
                    onDelete: canDeleteUser(d.me, r, apt: d.apt)
                        ? () => showDeleteUserFlow(context, me: d.me, target: r)
                        : null,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _ResidentCard(resident: r, data: d),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ResidentCard extends StatelessWidget {
  final AppUser resident;
  final AptData data;
  const _ResidentCard({required this.resident, required this.data});

  @override
  Widget build(BuildContext context) {
    final r = resident;
    final cs = Theme.of(context).colorScheme;
    final isManager = data.apt.managerId == r.id;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.open('/apt/${data.apt.id}/resident/${r.id}'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Avatar(text: r.initials, color: r.avatarColor, userId: r.id, photoRev: r.photoRev),
              const Gap(12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            r.displayName,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (isManager || r.role != UserRole.resident) ...[
                          const Gap(6),
                          Pill(
                            isManager ? context.t('role_manager') : Labels.role(context, r.role),
                            color: cs.primary,
                            icon: Labels.roleIcon(isManager ? UserRole.manager : r.role),
                          ),
                        ],
                        if (!r.active) ...[
                          const Gap(6),
                          Pill(context.t('inactive'), color: cs.outline),
                        ],
                      ],
                    ),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            [
                              '@${r.uniqueName}',
                              if (r.roomLabel.isNotEmpty) r.roomLabel,
                            ].join(' · '),
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                          ),
                        ),
                        const Gap(4),
                        SyncBadge(userId: r.id, size: 14),
                      ],
                    ),
                    const Gap(6),
                    // How much of the resident's profile is filled (name, phone, WhatsApp,
                    // email, job, room, emergency contact, move-in date).
                    Tooltip(
                      message: context.t('profile_completion_hint'),
                      child: Row(
                        children: [
                          Expanded(
                            child: LinearProgressIndicator(
                              value: r.profileCompletion,
                              minHeight: 3,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const Gap(6),
                          Text(
                            context.tf('profile_completion', {'p': (r.profileCompletion * 100).round()}),
                            style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              if (!isManager && data.me.role.rank > UserRole.manager.rank && r.role.rank < UserRole.buildingOwner.rank)
                IconButton(
                  tooltip: context.t('make_manager'),
                  icon: const Icon(Icons.manage_accounts_outlined),
                  onPressed: () async {
                    final ok = await confirm(context, title: context.tf('make_manager_q', {'name': r.displayName, 'apt': data.apt.name}));
                    if (!ok || !context.mounted) return;
                    AppUser? old;
                    for (final x in data.residents) {
                      if (x.id == data.apt.managerId) old = x;
                    }
                    await const PlacesRepo().setManager(actor: data.me, apt: data.apt, userId: r.id, user: r, oldManager: old);
                    if (context.mounted) showSnack(context, context.tf('now_manager', {'name': r.displayName}));
                  },
                ),
              const Gap(12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  MoneyText(r.netDue > 0 ? r.netDue : 0, colored: true),
                  Text(
                    context.t(r.netDue > 0.009 ? 'due' : 'clear'),
                    style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
