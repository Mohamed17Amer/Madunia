import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../core/firebase/fast.dart';
import '../../core/firebase/refs.dart';
import '../../core/l10n/l10n.dart';
import '../../core/models/app_user.dart';
import '../../core/services/notifications_repo.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/ui.dart';

/// Public pages required by Google Play (also linked from the store listing).
class LegalLinks {
  LegalLinks._();
  static const privacy = 'https://mdunia-4de29.web.app/privacy.html';
  static const deleteAccount = 'https://mdunia-4de29.web.app/delete-account.html';
}

/// "Delete my account": accounts are made by the apartment manager, so the
/// request goes to the manager and the platform owner, who delete it (and
/// its money history) from the residents list. The person is told what
/// happens and can also use the web page.
Future<void> requestAccountDeletion(BuildContext context, AppUser me, {String? managerId}) async {
  final ok = await confirm(
    context,
    title: context.t('delete_account_q'),
    message: context.t('delete_account_msg'),
    danger: true,
    okText: context.t('delete_account_send'),
  );
  if (!ok || !context.mounted) return;
  final title = context.t('delete_account_notif_title');
  final body = context.tf('delete_account_notif_body', {'name': me.displayName, 'user': me.uniqueName});
  try {
    final owners = await Fast.query(Refs.usersCol().where('role', isEqualTo: UserRole.platformOwner.key).limit(5));
    await Fast.commit(Refs.user(me.id).set({'deletionRequestedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true)));
    await Fast.commit(const NotificationsRepo().send(
      userIds: [?managerId, ...owners.docs.map((d) => d.id)],
      title: title,
      body: body,
      type: 'system',
      apartmentId: me.apartmentId,
      from: me,
    ));
    if (context.mounted) showSnack(context, context.t('delete_account_sent'));
  } catch (_) {
    if (context.mounted) showSnack(context, context.t('err_generic'), error: true);
  }
}

Future<void> openPrivacy() => Launch.url(LegalLinks.privacy, inside: true);
