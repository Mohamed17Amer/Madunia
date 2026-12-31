import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/app_user.dart';
import '../../core/models/bill_item.dart';
import '../../core/models/subscription.dart';
import '../../core/router/nav.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/money.dart';

/// A strip above an apartment / building screen when its subscription needs
/// attention (trial or paid period ending, grace, read-only).
class SubBanner extends StatelessWidget {
  final Subscription sub;
  final String type; // apartment | building
  final String id;
  /// Managers / owners get the "details" button.
  final bool canAct;
  const SubBanner({super.key, required this.sub, required this.type, required this.id, required this.canAct});

  static String text(BuildContext context, Subscription sub) {
    final days = sub.daysLeft() ?? 0;
    final end = sub.paidOrTrialEnd;
    return switch (sub.status()) {
      SubStatus.trial => context.tf('sub_banner_trial', {'n': days < 0 ? 0 : days}),
      SubStatus.active => context.tf('sub_banner_ending', {'n': days < 0 ? 0 : days}),
      SubStatus.grace => context.tf('sub_banner_grace', {
          'date': end == null ? '' : Dates.day(end.add(Duration(days: sub.graceDays))),
        }),
      SubStatus.expired => context.t('sub_banner_expired'),
      SubStatus.exempt => '',
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = sub.status();
    final bad = s == SubStatus.expired || s == SubStatus.grace;
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: bad ? cs.errorContainer : const Color(0xFFFFF4D6),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
          child: Row(
            children: [
              Icon(bad ? Icons.lock_clock_rounded : Icons.workspace_premium_rounded,
                  size: 20, color: bad ? cs.onErrorContainer : const Color(0xFF8A5A00)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text(context, sub),
                  style: TextStyle(color: bad ? cs.onErrorContainer : const Color(0xFF5C3D00), fontSize: 13),
                ),
              ),
              if (canAct)
                TextButton(
                  onPressed: () => context.open('/subscription/$type/$id'),
                  child: Text(context.t('sub_details')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown to a resident whose subscription share is unpaid 7 days after the 28th.
class ShareLockBanner extends StatelessWidget {
  final BillItem item;
  final AppUser me;
  const ShareLockBanner({super.key, required this.item, required this.me});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.errorContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
          child: Row(
            children: [
              Icon(Icons.lock_clock_rounded, size: 20, color: cs.onErrorContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.tf('share_lock_banner', {'amount': Money.format(item.remaining)}),
                  style: TextStyle(color: cs.onErrorContainer, fontSize: 13),
                ),
              ),
              if (me.apartmentId != null)
                TextButton(
                  onPressed: () => context.open('/apt/${me.apartmentId}/resident/${me.id}'),
                  child: Text(context.t('share_pay_now')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
