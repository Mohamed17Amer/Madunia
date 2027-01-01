import 'package:flutter/material.dart';

import '../../core/firebase/refs.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/services/activity_repo.dart';
import '../../core/services/users_repo.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/ui.dart';

/// Who may delete / stop whom:
/// - platform owner: anyone except themselves and other platform owners;
/// - building owner: managers and residents of apartments in their buildings;
/// - manager: residents of their own apartment.
bool canDeleteUser(AppUser me, AppUser target, {Apartment? apt}) {
  if (me.id == target.id) return false;
  if (target.isPlatformOwner) return false;
  if (me.isPlatformOwner) return true;
  if (me.role == UserRole.buildingOwner) {
    if (target.role.rank >= UserRole.buildingOwner.rank) return false;
    return apt != null &&
        apt.id == target.apartmentId &&
        apt.buildingId != null &&
        me.buildingIds.contains(apt.buildingId);
  }
  if (me.role == UserRole.manager) {
    return target.role == UserRole.resident && target.apartmentId == me.apartmentId;
  }
  return false;
}

/// Asks "stop the account" (keeps all data) or "delete for good" (typed
/// confirmation). Returns true when something changed.
Future<bool> showDeleteUserFlow(
  BuildContext context, {
  required AppUser me,
  required AppUser target,
}) async {
  const users = UsersRepo();
  final owes = target.netDue > 0.009;
  final choice = await showAppSheet<String>(
    context,
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Avatar(text: target.initials, color: target.avatarColor, userId: target.id, photoRev: target.photoRev),
            title: Text(target.displayName, style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('@${target.uniqueName} · ${Labels.role(context, target.role)}'),
          ),
          if (owes)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(context.tf('delete_owes_warning', {'amount': Money.format(target.netDue)})),
            ),
          if (target.active)
            OutlinedButton.icon(
              icon: const Icon(Icons.person_off_rounded),
              label: Text(context.t('stop_account')),
              onPressed: () => Navigator.pop(context, 'stop'),
            )
          else
            OutlinedButton.icon(
              icon: const Icon(Icons.person_rounded),
              label: Text(context.t('restart_account')),
              onPressed: () => Navigator.pop(context, 'start'),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
            child: Text(context.t('stop_account_hint'), style: const TextStyle(fontSize: 12)),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            icon: const Icon(Icons.delete_forever_rounded),
            label: Text(context.t('delete_user')),
            onPressed: () => Navigator.pop(context, 'delete'),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
            child: Text(context.t('delete_user_hint'), style: const TextStyle(fontSize: 12)),
          ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return false;
  try {
    if (choice == 'stop' || choice == 'start') {
      await users.update(target.id, {'active': choice == 'start'});
      await const ActivityRepo().log(
        target.apartmentId,
        me,
        choice == 'start' ? 'account_restarted' : 'account_stopped',
        target.displayName,
      );
      if (context.mounted) showSnack(context, context.t('saved'));
      return true;
    }
    // delete for good
    if (target.role == UserRole.buildingOwner && target.buildingIds.isNotEmpty) {
      showSnack(context, context.t('delete_owner_has_buildings'), error: true);
      return false;
    }
    final typed = await promptText(
      context,
      title: context.t('delete_user_q'),
      label: context.t('type_delete'),
    );
    if (!context.mounted || typed != context.t('delete_word')) return false;
    // A deleted manager leaves the apartment without a manager.
    final aptId = target.apartmentId;
    if (aptId != null && target.role == UserRole.manager) {
      final apt = await Refs.apartment(aptId).get();
      if (apt.data()?['managerId'] == target.id) {
        await Refs.apartment(aptId).update({'managerId': null});
      }
    }
    await users.deleteHard(target.id);
    await const ActivityRepo().log(aptId, me, 'resident_deleted', target.displayName);
    if (context.mounted) showSnack(context, context.t('user_deleted'));
    return true;
  } catch (_) {
    if (context.mounted) showSnack(context, context.t('err_generic'), error: true);
    return false;
  }
}
