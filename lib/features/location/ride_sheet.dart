import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/l10n/l10n.dart';
import '../../core/location/geo_link.dart';
import '../../core/location/location_service.dart';
import '../../core/models/apartment.dart';
import '../../core/models/app_user.dart';
import '../../core/services/places_repo.dart';
import '../../core/session/perms.dart';
import '../../core/session/session_cubit.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/ui.dart';
import 'location_pages.dart' show locErrorKey;

/// Order a ride: the pickup is the phone's current location (found
/// automatically) and the destination is the apartment the manager pinned —
/// or the other way round ("from the apartment").
Future<void> showRideSheet(BuildContext context) => showAppSheet<void>(context, const _RideSheet(), scroll: true);

class _RideSheet extends StatefulWidget {
  const _RideSheet();

  @override
  State<_RideSheet> createState() => _RideSheetState();
}

class _RideSheetState extends State<_RideSheet> {
  GeoPoint2? _here;
  LocError? _err;
  bool _locating = true;
  bool _toApartment = true;

  @override
  void initState() {
    super.initState();
    _locate();
  }

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _err = null;
    });
    final (pos, err) = await LocationService.instance.current();
    if (!mounted) return;
    setState(() {
      _locating = false;
      _err = err;
      _here = pos == null ? null : GeoPoint2(pos.latitude, pos.longitude);
    });
  }

  Future<void> _open(String url) async {
    Navigator.pop(context);
    await Launch.url(url);
  }

  /// Apps without a public "fill the trip" link: copy the destination, then open them.
  Future<void> _copyAndOpen(String url, GeoPoint2? dest) async {
    if (dest != null) {
      await Launch.copy(RideLinks.pin(dest));
      if (mounted) showSnack(context, context.t('ride_dest_copied'));
    }
    await _open(url);
  }

  @override
  Widget build(BuildContext context) {
    final st = context.watch<SessionCubit>().state;
    final Apartment? apt = st.apartment;
    final AppUser? me = st.user;
    final aptGeo = apt?.geo;
    final canPin = apt != null && me != null && Perms.canManageApartment(me, apt);
    final from = _toApartment ? _here : aptGeo;
    final to = _toApartment ? aptGeo : null;
    final aptName = apt == null ? null : (apt.geoLabel.isNotEmpty ? apt.geoLabel : apt.name);
    final cs = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(context.t('ride_title'), style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
          const Gap(8),
          if (aptGeo != null)
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: true, icon: const Icon(Icons.home_rounded), label: Text(context.t('ride_to_apt'))),
                ButtonSegment(value: false, icon: const Icon(Icons.logout_rounded), label: Text(context.t('ride_from_apt'))),
              ],
              selected: {_toApartment},
              onSelectionChanged: (v) => setState(() => _toApartment = v.first),
            ),
          const Gap(6),
          // Pickup
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.trip_origin_rounded, color: cs.primary),
            title: Text(context.t('ride_pickup')),
            subtitle: Text(!_toApartment
                ? (aptName ?? '')
                : _locating
                    ? context.t('ride_locating')
                    : _here != null
                        ? context.t('ride_here_ok')
                        : context.t(locErrorKey(_err ?? LocError.failed))),
            trailing: _toApartment && !_locating && _here == null
                ? IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _locate)
                : (_toApartment && _locating ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : null),
          ),
          // Destination
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.location_on_rounded, color: Colors.redAccent),
            title: Text(context.t('ride_dropoff')),
            subtitle: Text(!_toApartment
                ? context.t('ride_dropoff_choose')
                : aptGeo != null
                    ? (aptName ?? '')
                    : context.t(canPin ? 'ride_apt_unset_mgr' : 'ride_apt_unset')),
            trailing: canPin
                ? TextButton(
                    onPressed: () => _pinApartment(context, apt, me, _here),
                    child: Text(context.t(aptGeo == null ? 'ride_pin' : 'edit')),
                  )
                : null,
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.local_taxi_rounded),
            title: const Text('Uber'),
            subtitle: Text(context.t(to != null ? 'ride_filled_both' : 'ride_filled_pickup')),
            trailing: const Icon(Icons.open_in_new_rounded),
            onTap: () => _open(RideLinks.uber(from: from, to: to, toName: aptName, fromName: _toApartment ? null : aptName)),
          ),
          if (to != null)
            ListTile(
              leading: const Icon(Icons.map_rounded),
              title: Text(context.t('ride_maps')),
              subtitle: Text(context.t('ride_maps_hint')),
              trailing: const Icon(Icons.open_in_new_rounded),
              onTap: () => _open(RideLinks.maps(from: from, to: to)),
            ),
          for (final (name, icon, url) in const [
            ('Careem', Icons.directions_car_rounded, 'https://app.careem.com/rides'),
            ('inDrive', Icons.drive_eta_rounded, 'https://indrive.com/'),
            ('DiDi', Icons.car_rental_rounded, 'https://web.didiglobal.com/'),
          ])
            ListTile(
              leading: Icon(icon),
              title: Text(name),
              subtitle: Text(context.t(to != null ? 'ride_copy_hint' : 'ride_hint')),
              trailing: const Icon(Icons.open_in_new_rounded),
              onTap: () => _copyAndOpen(url, to),
            ),
        ],
      ),
    );
  }
}

/// Manager: set where the apartment is — paste a Google Maps link / coordinates,
/// or use the phone's location right now.
Future<void> _pinApartment(BuildContext context, Apartment apt, AppUser me, GeoPoint2? here) async {
  final link = TextEditingController();
  final label = TextEditingController(text: apt.geoLabel);
  final point = await showDialog<GeoPoint2>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final parsed = parseGeo(link.text);
        return AlertDialog(
          title: Text(ctx.t('ride_pin_title')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: link,
                  minLines: 1,
                  maxLines: 3,
                  onChanged: (_) => set(() {}),
                  decoration: InputDecoration(labelText: ctx.t('ride_pin_link'), helperText: ctx.t('ride_pin_link_hint'), helperMaxLines: 3),
                ),
                const Gap(8),
                if (link.text.isNotEmpty)
                  Text(parsed == null ? ctx.t('ride_pin_bad') : '✓ ${parsed.text}',
                      style: TextStyle(color: parsed == null ? Theme.of(ctx).colorScheme.error : Colors.green)),
                const Gap(8),
                TextField(controller: label, decoration: InputDecoration(labelText: ctx.t('ride_pin_label'))),
                if (here != null) ...[
                  const Gap(12),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.my_location_rounded),
                    label: Text(ctx.t('ride_pin_here')),
                    onPressed: () => Navigator.pop(ctx, here),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.t('cancel'))),
            FilledButton(onPressed: parsed == null ? null : () => Navigator.pop(ctx, parsed), child: Text(ctx.t('save'))),
          ],
        );
      },
    ),
  );
  if (point == null) return;
  try {
    await const PlacesRepo().updateApartment(apt.id, me, {
      'geo': {...point.toMap(), 'label': label.text.trim()},
    });
    if (context.mounted) showSnack(context, context.t('ride_pin_saved'));
  } catch (_) {
    if (context.mounted) showSnack(context, context.t('err_generic'), error: true);
  }
}
