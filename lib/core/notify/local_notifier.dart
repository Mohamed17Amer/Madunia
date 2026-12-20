import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../sounds/tones.dart';

/// Sound / importance groups. Each is an Android channel.
enum NotifyChannel {
  general('madunia_general', 'Madunia', null),
  daily('madunia_daily', 'Daily message', null),
  prayer('madunia_prayer', 'Prayer times', 'prayer_chime'),
  alarm('madunia_alarm', 'Alarms', 'alarm_tone'),
  todo('madunia_todo', 'To-do reminders', null),
  salawat('madunia_salawat', 'Salawat reminder', null);

  final String id;
  final String name;
  /// Android res/raw file (no extension), null = the phone's default sound.
  final String? sound;
  const NotifyChannel(this.id, this.name, this.sound);
}

/// Id ranges so each feature can clear only its own scheduled notifications.
class NotifyIds {
  NotifyIds._();
  static const daily = 2000; // + day index
  static const prayer = 3000; // + day * 10 + prayer
  static const alarm = 4000; // + alarm index * 10 + weekday
  static const todo = 6000; // + hash % 3000
  static const live = 9000; // in-app notifications shown on the phone
  static const salawat = 10000; // "صلِّ على محمد" every N minutes, up to 11999
  static const salawatEnd = 12000;
  static const buildingMaint = 12000; // + hash % 1000 (owner mode upkeep)
  static const leaseEnd = 13000; // + hash % 1000 (contract ends in 30 days)
}

/// Notifications on the phone itself (shown even when the app is closed for
/// scheduled ones). Works on Android and iOS; does nothing on web / desktop.
class LocalNotifier {
  LocalNotifier._();
  static final LocalNotifier instance = LocalNotifier._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  static bool get supported =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  /// iOS allows only 64 pending notifications, Android many more.
  static int get maxPending => defaultTargetPlatform == TargetPlatform.iOS ? 60 : 400;

  Future<void> init({void Function(String? payload)? onTap}) async {
    if (!supported || _ready) return;
    tzdata.initializeTimeZones();
    tz.setLocalLocation(_guessLocation());
    await _plugin.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_madunia'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (r) => onTap?.call(r.payload),
    );
    _ready = true;
  }

  /// The device time-zone (Egypt by default; otherwise the first zone with
  /// the same current offset — enough for scheduling by local clock time).
  static tz.Location _guessLocation() {
    final offset = DateTime.now().timeZoneOffset;
    final cairo = tz.getLocation('Africa/Cairo');
    if (tz.TZDateTime.now(cairo).timeZoneOffset == offset) return cairo;
    for (final l in tz.timeZoneDatabase.locations.values) {
      if (tz.TZDateTime.now(l).timeZoneOffset == offset) return l;
    }
    return tz.UTC;
  }

  /// Asks for notification (and exact alarm) permission. Returns false if refused.
  Future<bool> requestPermission() async {
    if (!supported) return false;
    await init();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      final ok = await android.requestNotificationsPermission() ?? true;
      try {
        await android.requestExactAlarmsPermission();
      } catch (_) {}
      return ok;
    }
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    return await ios?.requestPermissions(alert: true, badge: true, sound: true) ?? false;
  }

  NotificationDetails _details(NotifyChannel c, {String? body, Tone? tone}) {
    AndroidNotificationSound? sound = c.sound == null ? null : RawResourceAndroidNotificationSound(c.sound!);
    var id = c.id, name = c.name;
    if (tone != null) {
      // a channel's sound can't change later, so the id carries the tone
      id = '${c.id}_${tone.channelKey}';
      name = '${c.name} · ${tone.custom ? tone.label : tone.id}';
      sound = switch (tone.kind) {
        'raw' => RawResourceAndroidNotificationSound(tone.value),
        'uri' => UriAndroidNotificationSound(tone.value),
        _ => null,
      };
    }
    return NotificationDetails(
      android: AndroidNotificationDetails(
        id,
        name,
        importance: c == NotifyChannel.daily ? Importance.defaultImportance : Importance.high,
        priority: c == NotifyChannel.daily ? Priority.defaultPriority : Priority.high,
        sound: sound,
        playSound: true,
        category: c == NotifyChannel.alarm ? AndroidNotificationCategory.alarm : null,
        fullScreenIntent: c == NotifyChannel.alarm,
        styleInformation: body == null ? null : BigTextStyleInformation(body),
      ),
      iOS: const DarwinNotificationDetails(presentAlert: true, presentSound: true, presentBanner: true),
    );
  }

  Future<void> show(int id, String title, String body, {NotifyChannel channel = NotifyChannel.general, String? payload, Tone? tone}) async {
    if (!supported) return;
    await init();
    await _plugin.show(id, title, body, _details(channel, body: body, tone: tone), payload: payload);
  }

  /// One notification at [when] (local time). Past times are ignored.
  Future<void> schedule(
    int id,
    DateTime when,
    String title,
    String body, {
    NotifyChannel channel = NotifyChannel.general,
    String? payload,
    DateTimeComponents? repeat,
    Tone? tone,
  }) async {
    if (!supported) return;
    await init();
    if (repeat == null && when.isBefore(DateTime.now())) return;
    final at = tz.TZDateTime(tz.local, when.year, when.month, when.day, when.hour, when.minute, when.second);
    Future<void> go(AndroidScheduleMode mode) => _plugin.zonedSchedule(
      id,
      title,
      body,
      at,
      _details(channel, body: body, tone: tone),
      androidScheduleMode: mode,
      matchDateTimeComponents: repeat,
      payload: payload,
    );
    try {
      await go(AndroidScheduleMode.exactAllowWhileIdle);
    } catch (_) {
      // exact alarms not allowed on this phone: a few minutes late is still fine
      await go(AndroidScheduleMode.inexactAllowWhileIdle);
    }
  }

  Future<void> cancel(int id) async {
    if (!supported) return;
    await init();
    await _plugin.cancel(id);
  }

  /// Cancels every pending id in [from, to).
  Future<void> cancelRange(int from, int to) async {
    if (!supported) return;
    await init();
    final pending = await _plugin.pendingNotificationRequests();
    for (final p in pending) {
      if (p.id >= from && p.id < to) await _plugin.cancel(p.id);
    }
  }

  Future<int> pendingCount() async {
    if (!supported) return 0;
    await init();
    return (await _plugin.pendingNotificationRequests()).length;
  }
}
