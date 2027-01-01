import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/l10n/l10n.dart';
import '../../core/location/location_service.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/services/notifications_repo.dart';
import '../../core/services/places_repo.dart';
import '../../core/services/users_repo.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/ui.dart';
import '../chat/chat_pages.dart' show chatContacts;
import 'ride_sheet.dart';

final _loc = LocationService.instance;

String locErrorKey(LocError e) => switch (e) {
  LocError.serviceOff => 'loc_err_off',
  LocError.denied => 'loc_err_denied',
  LocError.deniedForever => 'loc_err_forever',
  LocError.failed => 'loc_err_failed',
};

/// First-time question: share my location with my apartment manager?
/// (Asked once; "Share" is the main button, and it can be turned off any time.)
Future<void> askLocationConsent(BuildContext context, AppUser me) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.share_location_rounded, size: 40),
      title: Text(c.t('loc_consent_title')),
      content: Text(c.t('loc_consent_body')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(c.t('not_now'))),
        FilledButton.icon(
          autofocus: true,
          icon: const Icon(Icons.check_rounded),
          onPressed: () => Navigator.pop(c, true),
          label: Text(c.t('loc_share_on')),
        ),
      ],
    ),
  );
  if (ok == true) {
    await _loc.setSharing(me, true);
    await _loc.pushMine(me, force: true);
  }
}

/// SOS: alert the manager / owners with live location, and offer WhatsApp.
Future<void> triggerSos(BuildContext context, AppUser me) async {
  final sure = await confirm(context, title: context.t('sos_q'), message: context.t('sos_q_body'), danger: true, okText: context.t('sos_send'));
  if (!sure || !context.mounted) return;
  final title = context.tf('sos_title', {'name': me.displayName});
  final mapsText = context.t('sos_map');
  final (_, pos, err) = await _loc.startSos(me);
  final link = pos == null ? '' : LocationService.mapsLink(pos.latitude, pos.longitude);
  // who gets it: apartment manager, building owners, platform owners
  final all = await const UsersRepo().watchAll().first;
  final apts = await const PlacesRepo().watchApartments().first;
  final apt = apts.where((a) => a.id == me.apartmentId).firstOrNull;
  final to = all
      .where((u) =>
          u.id != me.id &&
          (u.isPlatformOwner ||
              (apt != null && u.id == apt.managerId) ||
              (apt?.buildingId != null && u.isBuildingOwner && u.buildingIds.contains(apt!.buildingId))))
      .map((u) => u.id)
      .toSet();
  await const NotificationsRepo().send(
    userIds: to,
    title: title,
    body: link.isEmpty ? me.phoneNumber : '$mapsText: $link',
    type: 'sos',
    apartmentId: me.apartmentId,
    from: me,
  );
  if (!context.mounted) return;
  if (err != null) showSnack(context, context.t(locErrorKey(err)), error: true);
  await showAppSheet<void>(
    context,
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(Icons.sos_rounded, size: 48, color: Colors.red),
          Text(context.t('sos_sent'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
          const Gap(12),
          if (link.isNotEmpty)
            FilledButton.icon(
              icon: const Icon(Icons.share_rounded),
              label: Text(context.t('sos_whatsapp')),
              onPressed: () => Launch.whatsappShare('$title\n$mapsText: $link'),
            ),
          const Gap(8),
          OutlinedButton.icon(
            icon: const Icon(Icons.call_rounded),
            label: const Text('122'),
            onPressed: () => Launch.call('122'),
          ),
          const Gap(8),
          TextButton.icon(
            icon: const Icon(Icons.stop_circle_rounded),
            label: Text(context.t('sos_stop')),
            onPressed: () async {
              await _loc.stopSos();
              if (context.mounted) Navigator.pop(context);
            },
          ),
        ],
      ),
    ),
  );
}

/// "My location": sharing on/off, send now, SOS, order a ride.
class MyLocationPage extends StatefulWidget {
  const MyLocationPage({super.key});

  @override
  State<MyLocationPage> createState() => _MyLocationPageState();
}

class _MyLocationPageState extends State<MyLocationPage> {
  bool _busy = false;

  Future<void> _sendNow(AppUser me) async {
    setState(() => _busy = true);
    final (pos, err) = await _loc.pushMine(me, force: true);
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      showSnack(context, context.t(locErrorKey(err)), error: true);
      if (err == LocError.deniedForever) await _loc.openSettings();
      if (err == LocError.serviceOff) await _loc.openLocationSettings();
      return;
    }
    if (pos == null) return;
    final link = LocationService.mapsLink(pos.latitude, pos.longitude);
    await showAppSheet<void>(
      context,
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.t('loc_sent'), style: Theme.of(context).textTheme.titleMedium),
            SelectableText(link, textDirection: TextDirection.ltr),
            const Gap(10),
            FilledButton.icon(icon: const Icon(Icons.share_rounded), label: Text(context.t('share_whatsapp')), onPressed: () => Launch.whatsappShare(link)),
            const Gap(6),
            OutlinedButton.icon(
              icon: const Icon(Icons.copy_rounded),
              label: Text(context.t('copy')),
              onPressed: () async {
                await Launch.copy(link);
                if (mounted) showSnack(context, context.t('copied'));
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = context.watch<SessionCubit>().state.user;
    if (me == null) return const Scaffold(body: LoadingView());
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(context.t('my_location'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Constrained(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 120,
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: Colors.red, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
                    onPressed: () => triggerSos(context, me),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.sos_rounded, size: 44, color: Colors.white),
                        Text(context.t('sos_button'), style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),
                ),
                const Gap(12),
                Card(
                  child: SwitchListTile(
                    secondary: const Icon(Icons.share_location_rounded),
                    title: Text(context.t('loc_share_on')),
                    subtitle: Text(context.t(me.locShare ? 'loc_share_on_hint' : 'loc_share_off_hint')),
                    value: me.locShare,
                    onChanged: (v) async {
                      await _loc.setSharing(me, v);
                      if (v) await _loc.pushMine(me, force: true);
                    },
                  ),
                ),
                if (me.hasLocation)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.place_rounded),
                      title: Text(context.t('loc_last')),
                      subtitle: Text(Dates.relative(me.lastLocAt, ar: context.isAr)),
                      trailing: const Icon(Icons.map_rounded),
                      onTap: () => Launch.url(LocationService.mapsLink(me.lastLat!, me.lastLng!)),
                    ),
                  ),
                const Gap(8),
                FilledButton.tonalIcon(
                  icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.my_location_rounded),
                  label: Text(context.t('loc_send_now')),
                  onPressed: _busy ? null : () => _sendNow(me),
                ),
                const Gap(8),
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.local_taxi_rounded),
                  label: Text(context.t('ride_title')),
                  onPressed: () => showRideSheet(context),
                ),
                const Gap(12),
                Text(context.t('loc_privacy'), style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Manager / owners: last shared location of their people + active SOS.
class PeopleLocationsPage extends StatelessWidget {
  const PeopleLocationsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final me = context.watch<SessionCubit>().state.user;
    if (me == null) return const Scaffold(body: LoadingView());
    return Scaffold(
      appBar: AppBar(title: Text(context.t('people_locations'))),
      body: StreamBuilder<List<Apartment>>(
        stream: const PlacesRepo().watchApartments(),
        builder: (context, a) => StreamView<List<AppUser>>(
          stream: const UsersRepo().watchAll(),
          builder: (context, all) {
            final apts = a.data ?? const <Apartment>[];
            final mine = me.isPlatformOwner
                ? all.where((u) => u.id != me.id).toList()
                : chatContacts(me, all, apts).where((u) => me.isBuildingOwner || u.apartmentId == me.apartmentId).toList();
            final ids = mine.map((u) => u.id).toSet();
            final sharing = mine.where((u) => u.locShare).toList()
              ..sort((x, y) => (y.lastLocAt ?? DateTime(2000)).compareTo(x.lastLocAt ?? DateTime(2000)));
            final notSharing = mine.where((u) => !u.locShare).toList();
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Constrained(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      StreamBuilder<List<Map<String, dynamic>>>(
                        stream: _loc.activeSos(),
                        builder: (context, s) {
                          final list = (s.data ?? const []).where((x) => ids.contains(x['userId'])).toList();
                          return Column(
                            children: [
                              for (final x in list)
                                Card(
                                  color: Colors.red.withValues(alpha: 0.12),
                                  child: ListTile(
                                    leading: const Icon(Icons.sos_rounded, color: Colors.red),
                                    title: Text('${x['name']}'),
                                    subtitle: Text(context.t('sos_live')),
                                    trailing: Wrap(
                                      children: [
                                        if ((x['phone'] ?? '').toString().isNotEmpty)
                                          IconButton(icon: const Icon(Icons.call_rounded), onPressed: () => Launch.call('${x['phone']}')),
                                        if (x['lat'] != null)
                                          IconButton(
                                            icon: const Icon(Icons.map_rounded),
                                            onPressed: () => Launch.url(LocationService.mapsLink((x['lat'] as num).toDouble(), (x['lng'] as num).toDouble())),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                      Text(context.t('people_locations_hint'), style: const TextStyle(fontSize: 12)),
                      const Gap(8),
                      if (sharing.isEmpty) EmptyState(icon: Icons.location_off_rounded, title: context.t('loc_nobody')),
                      for (final u in sharing)
                        Card(
                          child: ListTile(
                            leading: Avatar(text: u.initials, color: u.avatarColor, userId: u.id, photoRev: u.photoRev),
                            title: Text(u.displayName),
                            subtitle: Text(u.hasLocation ? Dates.relative(u.lastLocAt, ar: context.isAr) : context.t('loc_no_fix')),
                            trailing: Wrap(
                              children: [
                                IconButton(
                                  tooltip: context.t('loc_request'),
                                  icon: const Icon(Icons.refresh_rounded),
                                  onPressed: () async {
                                    await const NotificationsRepo().send(
                                      userIds: {u.id},
                                      title: context.t('loc_request_title'),
                                      body: context.tf('loc_request_body', {'name': me.displayName}),
                                      type: 'loc_request',
                                      apartmentId: u.apartmentId,
                                      from: me,
                                    );
                                    if (context.mounted) showSnack(context, context.t('sent'));
                                  },
                                ),
                                if (u.hasLocation)
                                  IconButton(
                                    tooltip: context.t('open_map'),
                                    icon: const Icon(Icons.map_rounded),
                                    onPressed: () => Launch.url(LocationService.mapsLink(u.lastLat!, u.lastLng!)),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      if (notSharing.isNotEmpty) ...[
                        SectionTitle(context.tf('loc_not_sharing_n', {'n': notSharing.length})),
                        Text(notSharing.map((u) => u.displayName).join('، '), style: const TextStyle(fontSize: 12.5)),
                      ],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
