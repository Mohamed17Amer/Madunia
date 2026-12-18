import 'package:flutter/material.dart';

import '../firebase/refs.dart';
import '../l10n/l10n.dart';
import 'ui.dart';

/// Small cloud next to a person: ☁️✓ = saved on the server, ⏳ = still only
/// on this phone (it uploads by itself when the network is back).
/// Tap it for the account id (the Firestore document id).
class SyncBadge extends StatelessWidget {
  final String userId;
  final double size;
  const SyncBadge({super.key, required this.userId, this.size = 16});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: Refs.user(userId).snapshots(includeMetadataChanges: true),
      builder: (context, snap) {
        final pending = snap.data?.metadata.hasPendingWrites ?? false;
        final known = snap.hasData && (snap.data?.exists ?? false);
        final color = pending ? const Color(0xFFD28A1E) : const Color(0xFF2E7D6B);
        return InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => showAppSheet<void>(
            context,
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(pending ? Icons.cloud_upload_outlined : Icons.cloud_done_rounded, color: color),
                      const Gap(8),
                      Expanded(child: Text(context.t(pending ? 'sync_pending' : 'sync_done'), style: const TextStyle(fontWeight: FontWeight.w700))),
                    ],
                  ),
                  const Gap(6),
                  Text(context.t(pending ? 'sync_pending_hint' : 'sync_done_hint')),
                  const Gap(12),
                  Text(context.t('sync_id'), style: const TextStyle(fontSize: 12)),
                  SelectableText(userId, textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Icon(
              !known ? Icons.cloud_queue_rounded : (pending ? Icons.cloud_upload_outlined : Icons.cloud_done_rounded),
              size: size,
              color: known ? color : Theme.of(context).colorScheme.outline,
            ),
          ),
        );
      },
    );
  }
}
