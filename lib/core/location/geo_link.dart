/// A point on the map (apartment location, pickup, drop-off).
class GeoPoint2 {
  final double lat;
  final double lng;
  const GeoPoint2(this.lat, this.lng);

  bool get valid => lat.abs() <= 90 && lng.abs() <= 180 && !(lat == 0 && lng == 0);
  String get text => '${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';
  Map<String, dynamic> toMap() => {'lat': lat, 'lng': lng};

  static GeoPoint2? fromMap(Object? m) {
    if (m is! Map) return null;
    final lat = (m['lat'] as num?)?.toDouble();
    final lng = (m['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return null;
    final p = GeoPoint2(lat, lng);
    return p.valid ? p : null;
  }
}

/// Reads a location out of whatever the manager pastes: a Google Maps link
/// (place pin `!3d..!4d..`, `?q=lat,lng`, `@lat,lng`), plain "lat, lng", or
/// degrees-minutes-seconds like 29°57'59.6"N 30°56'50.1"E.
/// Short links (maps.app.goo.gl) can't be read offline — returns null.
GeoPoint2? parseGeo(String input) {
  var s = input.trim().replaceAll('+', ' ');
  try {
    s = Uri.decodeFull(s);
  } catch (_) {}
  double? d(String v) => double.tryParse(v);
  GeoPoint2? ok(double? a, double? b) {
    if (a == null || b == null) return null;
    final p = GeoPoint2(a, b);
    return p.valid ? p : null;
  }

  // 1) The place pin itself (most exact).
  final pin = RegExp(r'!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)').firstMatch(s);
  if (pin != null) return ok(d(pin[1]!), d(pin[2]!));
  // 2) ?q= / query= / destination= / ll=
  final q = RegExp(r'[?&](?:q|query|destination|ll|daddr)=(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)').firstMatch(s);
  if (q != null) return ok(d(q[1]!), d(q[2]!));
  // 3) Degrees, minutes, seconds.
  final dms = RegExp(r'''(\d+)°\s*(\d+)['′]\s*(\d+(?:\.\d+)?)["″]?\s*([NS])[\s,]*(\d+)°\s*(\d+)['′]\s*(\d+(?:\.\d+)?)["″]?\s*([EW])''').firstMatch(s);
  if (dms != null) {
    double conv(String a, String b, String c, String h) {
      final v = d(a)! + d(b)! / 60 + d(c)! / 3600;
      return (h == 'S' || h == 'W') ? -v : v;
    }
    return ok(conv(dms[1]!, dms[2]!, dms[3]!, dms[4]!), conv(dms[5]!, dms[6]!, dms[7]!, dms[8]!));
  }
  // 4) @lat,lng (map centre — close to the pin).
  final at = RegExp(r'@(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)').firstMatch(s);
  if (at != null) return ok(d(at[1]!), d(at[2]!));
  // 5) Plain "lat, lng".
  final plain = RegExp(r'^\s*(-?\d+(?:\.\d+)?)\s*[, ]\s*(-?\d+(?:\.\d+)?)\s*$').firstMatch(s);
  if (plain != null) return ok(d(plain[1]!), d(plain[2]!));
  return null;
}

/// Links that open ride / map apps already filled in.
class RideLinks {
  RideLinks._();

  static String _uberPoint(String k, GeoPoint2 p, [String? name]) =>
      '&$k[latitude]=${p.lat}&$k[longitude]=${p.lng}${name == null ? '' : '&$k[nickname]=${Uri.encodeComponent(name)}'}';

  /// Uber fills both pickup and drop-off. Null pickup = "my location" in Uber.
  static String uber({GeoPoint2? from, GeoPoint2? to, String? toName, String? fromName}) =>
      'https://m.uber.com/ul/?action=setPickup'
      '${from == null ? '&pickup=my_location' : _uberPoint('pickup', from, fromName)}'
      '${to == null ? '' : _uberPoint('dropoff', to, toName)}';

  /// Google Maps directions (driving).
  static String maps({GeoPoint2? from, required GeoPoint2 to}) =>
      'https://www.google.com/maps/dir/?api=1${from == null ? '' : '&origin=${from.text}'}&destination=${to.text}&travelmode=driving';

  static String pin(GeoPoint2 p) => 'https://maps.google.com/?q=${p.text}';
}
