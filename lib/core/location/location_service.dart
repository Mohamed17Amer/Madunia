import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';

import '../firebase/refs.dart';
import '../models/app_user.dart';

enum LocError { serviceOff, denied, deniedForever, failed }

/// Phone location + sharing it with the apartment manager (only with the
/// person's own consent) + SOS with live location.
class LocationService {
  LocationService._();
  static final LocationService instance = LocationService._();

  Timer? _liveTimer;
  String? _liveSosId;

  bool get liveSos => _liveTimer != null;

  /// Current position, asking for permission if needed.
  Future<(Position?, LocError?)> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return (null, LocError.serviceOff);
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied) return (null, LocError.denied);
      if (p == LocationPermission.deniedForever) return (null, LocError.deniedForever);
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
      );
      return (pos, null);
    } catch (_) {
      return (null, LocError.failed);
    }
  }

  static String mapsLink(double lat, double lng) => 'https://maps.google.com/?q=$lat,$lng';

  /// The person turns sharing on / off (their decision only).
  Future<void> setSharing(AppUser me, bool on) => Refs.user(me.id).set({
    'locShare': on,
    'locShareChangedAt': FieldValue.serverTimestamp(),
    if (!on) 'lastLoc': FieldValue.delete(),
  }, SetOptions(merge: true));

  /// Saves the current position on the person's account (if they share it).
  Future<(Position?, LocError?)> pushMine(AppUser me, {bool force = false}) async {
    if (!me.locShare && !force) return (null, null);
    final r = await current();
    final pos = r.$1;
    if (pos != null) {
      await Refs.user(me.id).set({
        'lastLoc': {'lat': pos.latitude, 'lng': pos.longitude, 'acc': pos.accuracy, 'at': FieldValue.serverTimestamp()},
      }, SetOptions(merge: true));
    }
    return r;
  }

  /// SOS: creates an alert with the location and keeps updating it every
  /// 20 seconds for 30 minutes while the app is open.
  Future<(String?, Position?, LocError?)> startSos(AppUser me) async {
    final r = await current();
    final pos = r.$1;
    final ref = await Refs.db.collection('sos').add({
      'userId': me.id,
      'name': me.displayName,
      'apartmentId': me.apartmentId,
      'phone': me.phoneNumber,
      'active': true,
      'lat': pos?.latitude,
      'lng': pos?.longitude,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    _liveSosId = ref.id;
    _liveTimer?.cancel();
    final started = DateTime.now();
    _liveTimer = Timer.periodic(const Duration(seconds: 20), (t) async {
      if (DateTime.now().difference(started) > const Duration(minutes: 30)) {
        await stopSos();
        return;
      }
      final p = (await current()).$1;
      if (p == null || _liveSosId == null) return;
      await Refs.db.collection('sos').doc(_liveSosId).update({
        'lat': p.latitude,
        'lng': p.longitude,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });
    return (ref.id, pos, r.$2);
  }

  Future<void> stopSos() async {
    _liveTimer?.cancel();
    _liveTimer = null;
    final id = _liveSosId;
    _liveSosId = null;
    if (id != null) {
      await Refs.db.collection('sos').doc(id).update({'active': false, 'endedAt': FieldValue.serverTimestamp()});
    }
  }

  Stream<List<Map<String, dynamic>>> activeSos() => Refs.db
      .collection('sos')
      .where('active', isEqualTo: true)
      .snapshots()
      .map((s) => s.docs.map((d) => {...d.data(), 'id': d.id}).toList());

  Future<void> openSettings() => Geolocator.openAppSettings();
  Future<void> openLocationSettings() => Geolocator.openLocationSettings();
}
