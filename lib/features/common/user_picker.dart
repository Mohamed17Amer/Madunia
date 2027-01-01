import 'package:flutter/material.dart';

import '../../core/firebase/fast.dart';
import '../../core/firebase/refs.dart';
import '../../core/l10n/l10n.dart';
import '../../core/l10n/labels.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/router/nav.dart';
import '../../core/services/activity_repo.dart';
import '../../core/services/places_repo.dart';
import '../../core/services/users_repo.dart';
import '../../core/utils/arabic.dart';
import '../../core/utils/launch.dart';
import '../../core/utils/usernames.dart';
import '../../core/widgets/celebration.dart';
import '../../core/widgets/ui.dart';

/// Search the existing accounts and pick one.
Future<AppUser?> pickExistingUser(
  BuildContext context, {
  required String title,
  bool Function(AppUser)? where,
}) => showAppSheet<AppUser>(context, _Picker(title: title, where: where));

class _Picker extends StatefulWidget {
  final String title;
  final bool Function(AppUser)? where;
  const _Picker({required this.title, this.where});

  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  late final _stream = const UsersRepo().watchAll();
  String _q = '';

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
        const Gap(10),
        TextField(
          autofocus: true,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search_rounded),
            hintText: context.t('search_people'),
          ),
          onChanged: (v) => setState(() => _q = v),
        ),
        const Gap(8),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.55),
          child: StreamView<List<AppUser>>(
            stream: _stream,
            builder: (context, all) {
              final q = Arabic.normalize(_q);
              final list = all.where((u) {
                if (u.isDemo || !u.active) return false;
                if (widget.where != null && !widget.where!(u)) return false;
                if (q.isEmpty) return true;
                return Arabic.normalize('${u.uniqueName} ${u.fullName} ${u.phoneNumber}').contains(q);
              }).toList();
              if (list.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(context.t('no_people_found'), textAlign: TextAlign.center),
                );
              }
              return ListView.builder(
                shrinkWrap: true,
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final u = list[i];
                  return ListTile(
                    leading: Avatar(text: u.initials, color: u.avatarColor, userId: u.id, photoRev: u.photoRev, size: 38),
                    title: Text(u.displayName),
                    subtitle: Text([
                      '@${u.uniqueName}',
                      Labels.role(context, u.role),
                      if (u.apartmentId == null) context.t('no_apartment_short'),
                    ].join(' · ')),
                    onTap: () => Navigator.pop(context, u),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}

/// "Add a resident": a new account, or someone who already has one.
Future<void> showAddResidentChoice(
  BuildContext context, {
  required AppUser me,
  required Apartment apt,
}) async {
  final choice = await showAppSheet<String>(
    context,
    Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.bolt_rounded),
            title: Text(context.t('quick_add_people')),
            subtitle: Text(context.t('quick_add_people_hint')),
            onTap: () => Navigator.pop(context, 'quick'),
          ),
          ListTile(
            leading: const Icon(Icons.person_add_alt_1_rounded),
            title: Text(context.t('add_new_person')),
            subtitle: Text(context.t('add_new_person_hint')),
            onTap: () => Navigator.pop(context, 'new'),
          ),
          ListTile(
            leading: const Icon(Icons.group_add_rounded),
            title: Text(context.t('add_existing_person')),
            subtitle: Text(context.t('add_existing_person_hint')),
            onTap: () => Navigator.pop(context, 'existing'),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted || choice == null) return;
  if (choice == 'quick') {
    await quickAddPeople(context, me: me, apt: apt);
    return;
  }
  if (choice == 'new') {
    context.open('/apt/${apt.id}/resident/new');
    return;
  }
  await addExistingToApartment(context, me: me, apt: apt);
}

/// Moves an existing account into [apt] as a resident (keeps their role if it
/// is manager or higher). Managers only see people without an apartment.
Future<void> addExistingToApartment(
  BuildContext context, {
  required AppUser me,
  required Apartment apt,
}) async {
  final u = await pickExistingUser(
    context,
    title: context.tf('add_existing_to', {'apt': apt.name}),
    where: (u) {
      if (u.id == me.id || u.apartmentId == apt.id || u.isBuildingOwner) return false;
      // The platform owner can move anyone; others pick people with no apartment.
      if (me.isPlatformOwner) return true;
      return u.apartmentId == null || u.apartmentId == Refs.legacyApartmentId;
    },
  );
  if (u == null || !context.mounted) return;
  final moving = u.apartmentId != null && u.apartmentId != Refs.legacyApartmentId;
  final ok = await confirm(
    context,
    title: context.tf('add_existing_q', {'name': u.displayName, 'apt': apt.name}),
    message: moving ? context.t('add_existing_moving') : null,
  );
  if (!ok || !context.mounted) return;
  try {
    await const UsersRepo().update(u.id, {
      'apartmentId': apt.id,
      if (u.role.rank < UserRole.manager.rank) 'role': UserRole.resident.key,
    });
    await const ActivityRepo().log(apt.id, me, 'resident_added', u.displayName);
    if (context.mounted) showSnack(context, context.tf('added_to_apt', {'name': u.displayName}));
  } catch (_) {
    if (context.mounted) showSnack(context, context.t('err_generic'), error: true);
  }
}

/// Makes a unique username from a name (name + random characters).
/// One quick check (server, or the device cache when the network is slow);
/// with 4 random characters a clash is practically impossible anyway.
Future<String> uniqueUsernameFor(String name) async {
  final u = Usernames.make(name, Usernames.suffix(4));
  if (!await const UsersRepo().isTaken(u)) return u;
  return Usernames.make(name, Usernames.suffix(6));
}

/// Creates a person right here (name + phone, the username is automatic),
/// without leaving the current form. Returns (id, display name) or null.
Future<(String, String)?> createPersonInline(
  BuildContext context, {
  required String title,
  UserRole role = UserRole.resident,
  String? apartmentId,
  List<String> buildingIds = const [],
}) async {
  final name = TextEditingController();
  final phone = TextEditingController();
  String? error;
  var busy = false;
  return showAppSheet<(String, String)>(
    context,
    StatefulBuilder(
      builder: (context, set) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const Gap(10),
            TextField(controller: name, autofocus: true, decoration: InputDecoration(labelText: context.t('full_name'))),
            const Gap(8),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: context.t('phone_optional')),
            ),
            const Gap(6),
            Text(context.t('username_auto_hint'), style: const TextStyle(fontSize: 12)),
            FormErrorBanner(error),
            const Gap(10),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (name.text.trim().isEmpty) {
                        set(() => error = context.t('v_required'));
                        return;
                      }
                      set(() => busy = true);
                      try {
                        final username = await uniqueUsernameFor(name.text);
                        final id = await const UsersRepo().create(
                          username: username,
                          fullName: name.text.trim(),
                          phoneNumber: phone.text.trim(),
                          role: role,
                          apartmentId: apartmentId,
                          buildingIds: buildingIds,
                        );
                        if (!context.mounted) return;
                        celebrate(context, context.tf('person_created', {'name': name.text.trim(), 'user': username}));
                        Navigator.pop(context, (id, name.text.trim()));
                      } catch (_) {
                        set(() {
                          busy = false;
                          error = context.t('err_generic');
                        });
                      }
                    },
              child: Text(context.t('create')),
            ),
          ],
        ),
      ),
    ),
    scroll: true,
  );
}


/// Add several people to [apt] without leaving the sheet: name, phone and
/// role (resident / manager) — "save & add another" keeps it open.
/// Nothing waits for the network (saved locally, syncs by itself).
Future<void> quickAddPeople(BuildContext context, {required AppUser me, required Apartment apt}) async {
  final name = TextEditingController();
  final phone = TextEditingController();
  var manager = false;
  var managerAway = false;
  final added = <String>[];
  String? error;
  final canManager = me.role.rank > UserRole.manager.rank || me.isManager;
  await showAppSheet<void>(
    context,
    StatefulBuilder(
      builder: (context, set) {
        Future<void> save({required bool again}) async {
          if (name.text.trim().isEmpty) {
            set(() => error = context.t('v_required'));
            return;
          }
          final username = Usernames.make(name.text, Usernames.suffix(4));
          final ref = Refs.usersCol().doc();
          final asManager = manager && canManager;
          await Fast.commit(ref.set(UsersRepo.newUserFields(
            username: username,
            fullName: name.text,
            phoneNumber: phone.text,
            role: asManager ? UserRole.manager : UserRole.resident,
            apartmentId: apt.id,
            livesHere: !(asManager && managerAway),
          )));
          if (asManager) {
            await const PlacesRepo().setManager(actor: me, apt: apt, userId: ref.id);
          }
          await const ActivityRepo().log(apt.id, me, 'resident_added', name.text.trim());
          added.add('${name.text.trim()}: $username');
          if (!context.mounted) return;
          showSnack(context, context.tf('person_created', {'name': name.text.trim(), 'user': username}));
          if (again) {
            set(() {
              name.clear();
              phone.clear();
              manager = false;
              managerAway = false;
              error = null;
            });
          } else {
            Navigator.pop(context);
          }
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(context.tf('quick_add_to', {'apt': apt.name}), style: Theme.of(context).textTheme.titleLarge),
              if (added.isNotEmpty) ...[
                const Gap(6),
                Text(context.tf('quick_added_n', {'n': added.length}), style: TextStyle(color: Theme.of(context).colorScheme.primary)),
              ],
              const Gap(10),
              TextField(controller: name, autofocus: true, decoration: InputDecoration(labelText: context.t('full_name'))),
              const Gap(8),
              TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: context.t('phone_optional'), helperText: context.t('username_auto_hint')),
              ),
              if (canManager) ...[
                const Gap(8),
                Wrap(
                  spacing: 6,
                  children: [
                    ChoiceChip(label: Text(context.t('qs_role_resident')), selected: !manager, onSelected: (_) => set(() => manager = false)),
                    ChoiceChip(label: Text(context.t('qs_role_manager')), selected: manager && !managerAway, onSelected: (_) => set(() { manager = true; managerAway = false; })),
                    ChoiceChip(label: Text(context.t('qs_role_managerAway')), selected: manager && managerAway, onSelected: (_) => set(() { manager = true; managerAway = true; })),
                  ],
                ),
              ],
              FormErrorBanner(error),
              const Gap(10),
              Row(
                children: [
                  Expanded(child: OutlinedButton(onPressed: () => save(again: true), child: Text(context.t('save_add_another')))),
                  const Gap(8),
                  Expanded(child: FilledButton(onPressed: () => save(again: false), child: Text(context.t('save')))),
                ],
              ),
              if (added.isNotEmpty)
                TextButton.icon(
                  icon: const Icon(Icons.copy_all_rounded),
                  label: Text(context.t('copy_usernames')),
                  onPressed: () async {
                    await Launch.copy(added.join('\n'));
                    if (context.mounted) showSnack(context, context.t('copied'));
                  },
                ),
            ],
          ),
        );
      },
    ),
    scroll: true,
  );
  WidgetsBinding.instance.addPostFrameCallback((_) {
    name.dispose();
    phone.dispose();
  });
}
