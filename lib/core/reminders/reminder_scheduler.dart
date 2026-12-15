import 'package:flutter_local_notifications/flutter_local_notifications.dart' show DateTimeComponents;

import '../notify/local_notifier.dart';
import '../prayer/prayer_times.dart';
import 'daily_messages.dart';
import 'reminder_settings.dart';

/// Texts the scheduler needs (passed in so this class has no UI dependency).
class ReminderTexts {
  final String dailyTitle;
  final String prayerTitle; // "حان الآن موعد صلاة {p}"
  final String prayerBody;
  final Map<Prayer, String> prayerNames;
  final String alarmTitle;
  final bool arabic;
  const ReminderTexts({
    required this.dailyTitle,
    required this.prayerTitle,
    required this.prayerBody,
    required this.prayerNames,
    required this.alarmTitle,
    required this.arabic,
  });
}

/// Puts the daily message, prayer reminders and alarms on the phone's own
/// schedule. Called when the app opens and whenever a setting changes, so
/// the next days are always queued (even if the app stays closed for days).
class ReminderScheduler {
  ReminderScheduler._();

  static final _n = LocalNotifier.instance;

  static Future<void> rescheduleAll(ReminderSettings s, ReminderTexts t) async {
    if (!LocalNotifier.supported) return;
    await scheduleDaily(s, t);
    await schedulePrayers(s, t);
    await scheduleAlarms(s, t);
  }

  /// Days to queue ahead, inside the phone's pending limit (iOS: 64).
  static int get _days => LocalNotifier.maxPending < 100 ? 6 : 21;

  static Future<void> scheduleDaily(ReminderSettings s, ReminderTexts t) async {
    await _n.cancelRange(NotifyIds.daily, NotifyIds.prayer);
    if (!s.dailyOn) return;
    final now = DateTime.now();
    for (var i = 0; i < _days; i++) {
      final day = DateTime(now.year, now.month, now.day + i, s.dailyHour, s.dailyMinute);
      await _n.schedule(
        NotifyIds.daily + i,
        day,
        t.dailyTitle,
        DailyMessages.forDay(day, arabic: t.arabic),
        channel: NotifyChannel.daily,
      );
    }
  }

  static Future<void> schedulePrayers(ReminderSettings s, ReminderTexts t) async {
    await _n.cancelRange(NotifyIds.prayer, NotifyIds.alarm);
    if (!s.prayerOn || s.prayers.isEmpty) return;
    final calc = s.calculator;
    final now = DateTime.now();
    for (var i = 0; i < _days; i++) {
      final times = calc.forDay(DateTime(now.year, now.month, now.day + i));
      for (final p in Prayer.values) {
        if (!s.prayers.contains(p)) continue;
        final at = times[p]!.add(Duration(minutes: s.offsets[p] ?? 0));
        final name = t.prayerNames[p] ?? p.name;
        await _n.schedule(
          NotifyIds.prayer + i * 10 + p.index,
          at,
          t.prayerTitle.replaceAll('{p}', name),
          t.prayerBody,
          channel: NotifyChannel.prayer,
        );
      }
    }
  }

  static Future<void> scheduleAlarms(ReminderSettings s, ReminderTexts t) async {
    await _n.cancelRange(NotifyIds.alarm, NotifyIds.todo);
    final now = DateTime.now();
    for (var i = 0; i < s.alarms.length && i < 100; i++) {
      final a = s.alarms[i];
      if (!a.enabled) continue;
      final title = a.label.isEmpty ? t.alarmTitle : a.label;
      final body = '${a.hour.toString().padLeft(2, '0')}:${a.minute.toString().padLeft(2, '0')}';
      if (a.days.isEmpty) {
        var at = DateTime(now.year, now.month, now.day, a.hour, a.minute);
        if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
        await _n.schedule(NotifyIds.alarm + i * 10, at, title, body, channel: NotifyChannel.alarm);
        continue;
      }
      for (final wd in a.days) {
        var at = DateTime(now.year, now.month, now.day, a.hour, a.minute);
        while (at.weekday != wd || !at.isAfter(now)) {
          at = at.add(const Duration(days: 1));
        }
        await _n.schedule(
          NotifyIds.alarm + i * 10 + wd,
          at,
          title,
          body,
          channel: NotifyChannel.alarm,
          repeat: DateTimeComponents.dayOfWeekAndTime,
        );
      }
    }
  }

  /// Next alarm time for display.
  static DateTime? nextAlarm(Alarm a) {
    if (!a.enabled) return null;
    final now = DateTime.now();
    var at = DateTime(now.year, now.month, now.day, a.hour, a.minute);
    for (var k = 0; k < 8; k++) {
      if (at.isAfter(now) && (a.days.isEmpty || a.days.contains(at.weekday))) return at;
      at = at.add(const Duration(days: 1));
    }
    return null;
  }
}
