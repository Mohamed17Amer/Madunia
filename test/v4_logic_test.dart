import 'package:flutter_test/flutter_test.dart';
import 'package:madunia/core/prayer/prayer_times.dart';
import 'package:madunia/core/reminders/daily_messages.dart';
import 'package:madunia/core/reminders/reminder_settings.dart';

void main() {
  test('Cairo prayer times (Egyptian method) within 2 minutes', () {
    final t = PrayerTimes.cairo.forDay(DateTime(2026, 12, 15));
    // expected in UTC (Cairo is UTC+2 in December): 05:11, 11:52, 14:38, 16:58, 18:20
    final expected = {
      Prayer.fajr: DateTime.utc(2026, 12, 15, 3, 11),
      Prayer.dhuhr: DateTime.utc(2026, 12, 15, 9, 52),
      Prayer.asr: DateTime.utc(2026, 12, 15, 12, 38),
      Prayer.maghrib: DateTime.utc(2026, 12, 15, 14, 58),
      Prayer.isha: DateTime.utc(2026, 12, 15, 16, 20),
    };
    for (final p in Prayer.values) {
      final diff = t[p]!.toUtc().difference(expected[p]!).inMinutes.abs();
      expect(diff, lessThanOrEqualTo(2), reason: p.name);
    }
  });

  test('reminder settings survive a save / load', () {
    const s = ReminderSettings(
      dailyHour: 7,
      prayers: {Prayer.fajr, Prayer.isha},
      offsets: {Prayer.fajr: 2},
      lat: 31.2,
      lng: 29.9,
      alarms: [Alarm(hour: 6, minute: 30, label: 'شغل', days: [1, 2, 3])],
    );
    final back = ReminderSettings.fromJson(s.toJson());
    expect(back.dailyHour, 7);
    expect(back.prayers, {Prayer.fajr, Prayer.isha});
    expect(back.offsets[Prayer.fajr], 2);
    expect(back.alarms.single.label, 'شغل');
    expect(back.alarms.single.days, [1, 2, 3]);
  });

  test('daily message is stable for a day', () {
    final d = DateTime(2026, 12, 15, 8);
    expect(DailyMessages.forDay(d, arabic: true), DailyMessages.forDay(DateTime(2026, 12, 15, 20), arabic: true));
    expect(DailyMessages.forDay(d, arabic: true), isNot(DailyMessages.forDay(d.add(const Duration(days: 1)), arabic: true)));
  });
}
