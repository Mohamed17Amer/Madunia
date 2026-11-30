import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/app_user.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/arabic.dart';
import '../../core/widgets/ui.dart';

class _Topic {
  final String key; // guide_<key>_t / guide_<key>_b
  final IconData icon;
  final Set<UserRole>? roles; // null = everyone
  const _Topic(this.key, this.icon, [this.roles]);
}

const _managers = {UserRole.manager, UserRole.buildingOwner, UserRole.platformOwner};
const _owners = {UserRole.buildingOwner, UserRole.platformOwner};

const _topics = [
  _Topic('login', Icons.login_rounded),
  _Topic('bill', Icons.receipt_long_rounded),
  _Topic('pay', Icons.payments_rounded),
  _Topic('receipts', Icons.receipt_rounded),
  _Topic('maintenance', Icons.build_rounded),
  _Topic('chat', Icons.forum_rounded),
  _Topic('stories', Icons.amp_stories_rounded),
  _Topic('search', Icons.search_rounded),
  _Topic('assistant', Icons.smart_toy_rounded),
  _Topic('calc', Icons.calculate_rounded),
  _Topic('copy', Icons.copy_all_rounded),
  _Topic('export', Icons.ios_share_rounded),
  _Topic('id', Icons.badge_rounded),
  _Topic('security', Icons.lock_rounded),
  _Topic('offline', Icons.cloud_off_rounded),
  _Topic('add_bills', Icons.post_add_rounded, _managers),
  _Topic('split', Icons.call_split_rounded, _managers),
  _Topic('recurring', Icons.event_repeat_rounded, _managers),
  _Topic('ledger', Icons.account_balance_rounded, _managers),
  _Topic('deposits', Icons.savings_rounded, _managers),
  _Topic('import', Icons.upload_file_rounded, _managers),
  _Topic('roles', Icons.admin_panel_settings_rounded, _managers),
  _Topic('ids_review', Icons.verified_user_rounded, _managers),
  _Topic('buildings', Icons.apartment_rounded, _owners),
];

/// How to use the app, by role, with search.
class GuidePage extends StatefulWidget {
  const GuidePage({super.key});

  @override
  State<GuidePage> createState() => _GuidePageState();
}

class _GuidePageState extends State<GuidePage> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final me = context.select((SessionCubit c) => c.state.user);
    final role = me?.role ?? UserRole.resident;
    final q = Arabic.normalize(_q);
    final list = _topics
        .where((t) => t.roles == null || t.roles!.contains(role))
        .where((t) => q.isEmpty || Arabic.normalize('${context.t('guide_${t.key}_t')} ${context.t('guide_${t.key}_b')}').contains(q))
        .toList();
    return Scaffold(
      appBar: AppBar(title: Text(context.t('guide'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Constrained(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(context.t('guide_intro')),
                const Gap(10),
                TextField(
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: context.t('guide_search')),
                  onChanged: (v) => setState(() => _q = v),
                ),
                const Gap(10),
                for (final t in list)
                  Card(
                    child: ExpansionTile(
                      leading: Icon(t.icon),
                      title: Text(context.t('guide_${t.key}_t'), style: const TextStyle(fontWeight: FontWeight.w700)),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      children: [SelectableText(context.t('guide_${t.key}_b'))],
                    ),
                  ),
                const Gap(12),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.smart_toy_rounded),
                  label: Text(context.t('guide_ask')),
                  onPressed: () => context.push('/assistant'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
