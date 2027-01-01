import 'package:flutter_test/flutter_test.dart';
import 'package:madunia/core/location/geo_link.dart';

void main() {
  test('reads the pin from a Google Maps place link', () {
    const link = "https://www.google.com/maps/place/29%C2%B057'59.6%22N+30%C2%B056'50.1%22E/@29.966546,30.9446676,17z/data=!3m1!4b1!4m4!3m3!8m2!3d29.966546!4d30.9472425?hl=en";
    final p = parseGeo(link)!;
    expect(p.lat, closeTo(29.966546, 1e-6));
    expect(p.lng, closeTo(30.9472425, 1e-6));
  });

  test('other formats', () {
    expect(parseGeo('29.9665, 30.9472')!.lng, closeTo(30.9472, 1e-6));
    expect(parseGeo('https://maps.google.com/?q=30.0444,31.2357')!.lat, closeTo(30.0444, 1e-6));
    final dms = parseGeo('29°57\'59.6"N 30°56\'50.1"E')!;
    expect(dms.lat, closeTo(29.966556, 1e-5));
    expect(dms.lng, closeTo(30.947250, 1e-5));
    expect(parseGeo('https://maps.app.goo.gl/abc'), isNull);
    expect(parseGeo('hello'), isNull);
  });

  test('ride links carry both points', () {
    const a = GeoPoint2(30.0, 31.0), b = GeoPoint2(29.966546, 30.9472425);
    final u = RideLinks.uber(from: a, to: b, toName: 'شقة 1');
    expect(u, contains('pickup[latitude]=30.0'));
    expect(u, contains('dropoff[longitude]=30.9472425'));
    expect(RideLinks.uber(to: b), contains('pickup=my_location'));
    expect(RideLinks.maps(from: a, to: b), contains('destination=29.966546,30.94724'));
  });
}
