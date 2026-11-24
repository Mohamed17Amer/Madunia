import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/records.dart';
import '../../core/services/activity_repo.dart';
import '../../core/utils/dates.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import '../common/apt_loader.dart';

/// Who did what in the apartment (append-only).
class ActivityPage extends StatelessWidget {
  final String aptId;
  const ActivityPage({super.key, required this.aptId});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.t('activity')), actions: const [ShotButton()]),
    body: AptLoader(
      aptId: aptId,
      requireManage: true,
      builder: (context, d) => StreamView<List<ActivityEntry>>(
        stream: const ActivityRepo().watch(aptId),
        builder: (context, list) {
          if (list.isEmpty) {
            return EmptyState(icon: Icons.history_rounded, title: context.t('no_activity'));
          }
          final cs = Theme.of(context).colorScheme;
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: list.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final a = list[i];
              final label = context.t('act_${a.action}');
              return Constrained(
                child: ItemActions(
                  shotName: 'activity',
                  copyText: () => [
                    '${a.actorName}: ${label.startsWith('act_') ? a.action : label}',
                    if (a.details.isNotEmpty) a.details,
                    Dates.dayTime(a.createdAt),
                  ].join('\n'),
                  child: ListTile(
                  leading: Icon(Icons.bolt_rounded, color: cs.primary),
                  title: Text('${a.actorName}: ${label.startsWith('act_') ? a.action : label}'),
                  subtitle: Text([
                    if (a.details.isNotEmpty) a.details,
                    Dates.dayTime(a.createdAt),
                  ].join(' · ')),
                  ),
                ),
              );
            },
          );
        },
      ),
    ),
  );
}
