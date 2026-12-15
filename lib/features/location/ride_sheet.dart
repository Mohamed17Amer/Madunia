import 'package:flutter/material.dart';

import '../../core/l10n/l10n.dart';
import '../../core/utils/launch.dart';
import '../../core/widgets/ui.dart';

/// Order a ride from the app the person already uses. Universal links open
/// the installed app, or the website / store if it isn't installed.
Future<void> showRideSheet(BuildContext context) => showAppSheet<void>(
  context,
  Padding(
    padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(context.t('ride_title'), style: Theme.of(context).textTheme.titleLarge),
        Text(context.t('ride_hint'), style: const TextStyle(fontSize: 12)),
        const Gap(8),
        for (final (name, icon, url) in const [
          ('Uber', Icons.local_taxi_rounded, 'https://m.uber.com/ul/?action=setPickup&pickup=my_location'),
          ('Careem', Icons.directions_car_rounded, 'https://app.careem.com/rides'),
          ('inDrive', Icons.drive_eta_rounded, 'https://indrive.com/'),
          ('DiDi', Icons.car_rental_rounded, 'https://web.didiglobal.com/'),
        ])
          ListTile(
            leading: Icon(icon),
            title: Text(name),
            trailing: const Icon(Icons.open_in_new_rounded),
            onTap: () {
              Navigator.pop(context);
              Launch.url(url);
            },
          ),
      ],
    ),
  ),
);
