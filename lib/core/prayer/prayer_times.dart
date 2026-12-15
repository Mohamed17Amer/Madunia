import 'dart:math' as math;

enum Prayer { fajr, dhuhr, asr, maghrib, isha }

/// Prayer times worked out on the phone (no internet), PrayTimes.org method.
/// Default = Egyptian General Authority of Survey (Fajr 19.5°, Isha 17.5°),
/// Asr: Shafi'i (shadow = 1). Times shift a minute or two from mosque
/// timetables; the reminder screen lets the person nudge each prayer.
class PrayerTimes {
  final double lat;
  final double lng;
  final double fajrAngle;
  final double ishaAngle;
  final int asrFactor;

  const PrayerTimes({
    required this.lat,
    required this.lng,
    this.fajrAngle = 19.5,
    this.ishaAngle = 17.5,
    this.asrFactor = 1,
  });

  /// Cairo, if the person never shared a location.
  static const cairo = PrayerTimes(lat: 30.0444, lng: 31.2357);

  static double _rad(double d) => d * math.pi / 180;
  static double _deg(double r) => r * 180 / math.pi;
  static double _fix(double a, double b) {
    final x = a - b * (a / b).floorToDouble();
    return x < 0 ? x + b : x;
  }

  /// Sun declination and equation of time for a Julian date.
  static (double, double) _sun(double jd) {
    final d = jd - 2451545.0;
    final g = _fix(357.529 + 0.98560028 * d, 360);
    final q = _fix(280.459 + 0.98564736 * d, 360);
    final l = _fix(q + 1.915 * math.sin(_rad(g)) + 0.020 * math.sin(_rad(2 * g)), 360);
    final e = 23.439 - 0.00000036 * d;
    final ra = _fix(_deg(math.atan2(math.cos(_rad(e)) * math.sin(_rad(l)), math.cos(_rad(l)))) / 15, 24);
    final eqt = q / 15 - ra;
    final decl = _deg(math.asin(math.sin(_rad(e)) * math.sin(_rad(l))));
    return (decl, eqt);
  }

  static double _julian(int y, int m, int d) {
    if (m <= 2) {
      y -= 1;
      m += 12;
    }
    final a = (y / 100).floor();
    final b = 2 - a + (a / 4).floor();
    return (365.25 * (y + 4716)).floor() + (30.6001 * (m + 1)).floor() + d + b - 1524.5;
  }

  /// Local times for [day] (uses the phone's UTC offset on that day).
  Map<Prayer, DateTime> forDay(DateTime day) {
    final tzHours = DateTime(day.year, day.month, day.day, 12).timeZoneOffset.inMinutes / 60;
    final jd = _julian(day.year, day.month, day.day) - lng / (15 * 24);

    double midDay(double t) => _fix(12 - _sun(jd + t).$2, 24);
    // time (hours) when the sun is [angle] degrees below / at a given point
    double sunAngleTime(double angle, double t, {bool ccw = false}) {
      final decl = _sun(jd + t).$1;
      final noon = midDay(t);
      final x = (-math.sin(_rad(angle)) - math.sin(_rad(decl)) * math.sin(_rad(lat))) /
          (math.cos(_rad(decl)) * math.cos(_rad(lat)));
      final h = _deg(math.acos(x.clamp(-1.0, 1.0))) / 15;
      return noon + (ccw ? -h : h);
    }

    double asrTime(double t) {
      final decl = _sun(jd + t).$1;
      final angle = -_deg(_acot(asrFactor + math.tan(_rad((lat - decl).abs()))));
      return sunAngleTime(angle, t);
    }

    // first guesses (day portions), then one refinement like PrayTimes
    var fajr = sunAngleTime(fajrAngle, 5 / 24, ccw: true);
    var dhuhr = midDay(12 / 24);
    var asr = asrTime(13 / 24);
    var maghrib = sunAngleTime(0.833, 18 / 24);
    var isha = sunAngleTime(ishaAngle, 18 / 24);
    fajr = sunAngleTime(fajrAngle, fajr / 24, ccw: true);
    dhuhr = midDay(dhuhr / 24);
    asr = asrTime(asr / 24);
    maghrib = sunAngleTime(0.833, maghrib / 24);
    isha = sunAngleTime(ishaAngle, isha / 24);

    DateTime at(double hours) {
      final h = hours + tzHours - lng / 15;
      final minutes = (h * 60).round();
      return DateTime(day.year, day.month, day.day).add(Duration(minutes: minutes));
    }

    return {
      Prayer.fajr: at(fajr),
      Prayer.dhuhr: at(dhuhr + 2 / 60), // a little after zawal, like the Egyptian timetable
      Prayer.asr: at(asr),
      Prayer.maghrib: at(maghrib + 1 / 60),
      Prayer.isha: at(isha),
    };
  }

  static double _acot(double x) => math.atan(1 / x);
}
