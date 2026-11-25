import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/records.dart';
import '../../core/services/notifications_repo.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/dates.dart';
import '../../core/widgets/attachments.dart';
import '../../core/widgets/item_actions.dart';
import '../../core/widgets/ui.dart';
import 'inbox_cubit.dart';

class NotificationsPage extends StatelessWidget {
  final bool embedded;
  const NotificationsPage({super.key, this.embedded = false});

  static IconData iconFor(String type) => switch (type) {
    'bill' => Icons.receipt_long_rounded,
    'payment' => Icons.verified_rounded,
    'maintenance' => Icons.build_rounded,
    'announcement' => Icons.campaign_rounded,
    'reminder' => Icons.alarm_rounded,
    'inquiry' => Icons.forum_rounded,
    _ => Icons.notifications_rounded,
  };

  @override
  Widget build(BuildContext context) {
    const repo = NotificationsRepo();
    final me = context.select((SessionCubit c) => c.state.user);
    final body = BlocBuilder<InboxCubit, InboxState>(
      builder: (context, s) {
        if (s.items.isEmpty) {
          return EmptyState(icon: Icons.notifications_none_rounded, title: context.t('no_notifications'));
        }
        final cs = Theme.of(context).colorScheme;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Constrained(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(context.tf('n_unread', {'n': s.unread}))),
                      TextButton(
                        onPressed: s.unread == 0 ? null : () => repo.markAllRead(s.items),
                        child: Text(context.t('mark_all_read')),
                      ),
                      TextButton(
                        onPressed: () => repo.clearRead(s.items),
                        child: Text(context.t('clear_read')),
                      ),
                    ],
                  ),
                  for (final n in s.items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Dismissible(
                        key: ValueKey(n.id),
                        onDismissed: (_) => repo.delete(n.id),
                        background: Container(color: cs.errorContainer),
                        child: ItemActions(
                          shotName: 'notification',
                          copyText: () => [n.title, if (n.body.isNotEmpty) n.body].join('\n'),
                          child: Card(
                          color: n.read ? null : cs.primaryContainer.withValues(alpha: 0.45),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                          ListTile(
                            leading: Icon(iconFor(n.type), color: cs.primary),
                            title: Text(n.title, style: TextStyle(fontWeight: n.read ? FontWeight.w500 : FontWeight.w800)),
                            subtitle: Text([
                              if (n.body.isNotEmpty) n.body,
                              [
                                if (n.fromName.isNotEmpty) n.fromName,
                                Dates.relative(n.createdAt, ar: context.isAr),
                              ].join(' · '),
                            ].join('\n')),
                            isThreeLine: n.body.isNotEmpty,
                            onTap: n.read ? null : () => repo.markRead(n.id),
                          ),
                          if (n.filesPath != null && me != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                              child: AttachmentStrip(ownerPath: n.filesPath!, actor: me, canAdd: false),
                            ),
                            ],
                          ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
    if (embedded) return body;
    return Scaffold(appBar: AppBar(title: Text(context.t('notifications')), actions: const [ShotButton()]), body: body);
  }
}

/// Bell with unread badge for app bars.
class NotificationBell extends StatelessWidget {
  final VoidCallback onTap;
  const NotificationBell({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final n = context.select((InboxCubit c) => c.state.unread);
    return IconButton(
      tooltip: context.t('notifications'),
      onPressed: onTap,
      icon: Badge(
        isLabelVisible: n > 0,
        label: Text(n > 99 ? '99+' : '$n'),
        child: const Icon(Icons.notifications_rounded),
      ),
    );
  }
}

/// Shows a snackbar when a notification arrives while the app is open.
class FreshNotificationListener extends StatelessWidget {
  final Widget child;
  const FreshNotificationListener({super.key, required this.child});

  @override
  Widget build(BuildContext context) => BlocListener<InboxCubit, InboxState>(
    listenWhen: (a, b) => b.fresh != null && a.fresh?.id != b.fresh?.id,
    listener: (context, s) {
      final AppNotification n = s.fresh!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(NotificationsPage.iconFor(n.type), color: Colors.white),
              const Gap(10),
              Expanded(child: Text(n.body.isEmpty ? n.title : '${n.title}: ${n.body}')),
            ],
          ),
          duration: const Duration(seconds: 5),
        ),
      );
    },
    child: child,
  );
}
