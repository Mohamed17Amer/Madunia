import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/l10n.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/services/places_repo.dart';
import '../../core/widgets/ui.dart';
import 'user_picker.dart';

/// Quick actions on one apartment for its building owner / the platform owner:
/// rename it, add a resident under its manager, open it, open its settings.
Future<void> showApartmentActions(
  BuildContext context, {
  required AppUser me,
  required Apartment apt,
  String? managerName,
}) async {
  final action = await showAppSheet<String>(
    context,
    Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(apt.name, style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: managerName != null || apt.managerId == null
                ? Text('${context.t('manager')}: ${managerName ?? context.t('none')}')
                : null,
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.drive_file_rename_outline_rounded),
            title: Text(context.t('apt_rename')),
            onTap: () => Navigator.pop(context, 'rename'),
          ),
          ListTile(
            leading: const Icon(Icons.person_add_alt_1_rounded),
            title: Text(context.t('apt_add_resident')),
            subtitle: managerName != null
                ? Text(context.tf('apt_add_resident_under', {'name': managerName}))
                : (apt.managerId == null ? Text(context.t('apt_add_resident_no_mgr')) : null),
            onTap: () => Navigator.pop(context, 'resident'),
          ),
          ListTile(
            leading: const Icon(Icons.group_add_rounded),
            title: Text(context.t('add_existing_person')),
            subtitle: Text(context.t('add_existing_person_hint')),
            onTap: () => Navigator.pop(context, 'existing'),
          ),
          ListTile(
            leading: const Icon(Icons.space_dashboard_rounded),
            title: Text(context.t('apt_open')),
            onTap: () => Navigator.pop(context, 'open'),
          ),
          ListTile(
            leading: const Icon(Icons.tune_rounded),
            title: Text(context.t('apt_settings')),
            subtitle: Text(context.t('apt_settings_hint')),
            onTap: () => Navigator.pop(context, 'settings'),
          ),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case 'rename':
      final name = await promptText(
        context,
        title: context.t('apt_rename'),
        label: context.t('apt_name'),
        initial: apt.name,
      );
      if (name == null || name.trim().isEmpty || name.trim() == apt.name) return;
      try {
        await const PlacesRepo().updateApartment(apt.id, me, {'name': name.trim()});
        if (context.mounted) showSnack(context, context.t('saved'));
      } catch (_) {
        if (context.mounted) showSnack(context, context.t('err_generic'), error: true);
      }
    case 'resident':
      context.push('/apt/${apt.id}/resident/new');
    case 'existing':
      await addExistingToApartment(context, me: me, apt: apt);
    case 'open':
      context.push('/apt/${apt.id}');
    case 'settings':
      context.push('/apt/${apt.id}/settings');
  }
}
