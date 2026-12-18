import 'dart:async';

import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/location/location_service.dart';
import '../../core/models/app_user.dart';
import '../../core/notify/local_notifier.dart';
import '../../core/notify/phone_bridge.dart';
import '../../core/reminders/reminder_scheduler.dart';
import '../../core/reminders/reminder_settings.dart';
import '../../core/reminders/reminder_texts.dart';
import '../../core/router/nav.dart';
import '../../core/session/session_cubit.dart';
import '../../core/sounds/tones.dart';
import '../location/location_pages.dart';

/// Everything that runs quietly once someone is signed in: phone
/// notifications, the morning message / prayer / alarm schedule, and
/// location sharing (only for people who turned it on).
class BackgroundServices {
  BackgroundServices._();
  static final BackgroundServices instance = BackgroundServices._();

  Timer? _locTimer;
  String? _uid;

  Future<void> start(BuildContext context, AppUser me) async {
    if (_uid == me.id) return;
    _uid = me.id;
    // each profile on this phone keeps its own tones
    Tones.uid = me.id;
    // crash reports show which account hit the problem (id only, no name)
    if (LocalNotifier.supported) {
      try {
        await FirebaseCrashlytics.instance.setUserIdentifier(me.id);
      } catch (e) {
        if (kDebugMode) debugPrint('crashlytics user: $e');
      }
    }
    final router = GoRouter.of(context);
    final session = context.read<SessionCubit>();
    final texts = reminderTexts(context);
    await LocalNotifier.instance.init(onTap: (route) {
      if (route != null && route.startsWith('/')) router.open(route);
    });
    final settings = await ReminderStore.load();
    if (LocalNotifier.supported) {
      await LocalNotifier.instance.requestPermission();
      await ReminderScheduler.rescheduleAll(settings, texts);
    }
    if (settings.phoneNotifications && !me.isDemo) {
      PhoneBridge.instance.start(me.id, onSpecial: (n) {
        final u = session.state.user;
        if (n.type == 'loc_request' && u != null) LocationService.instance.pushMine(u);
      });
    }
    _startLocation(session);
    if (!context.mounted) return;
    await _askLocationOnce(context, me);
  }

  /// Every 5 minutes while the app is open: refresh the location of a
  /// person who shares it (reads the latest account, so turning sharing
  /// off stops it at once).
  void _startLocation(SessionCubit session) {
    _locTimer?.cancel();
    if (!LocalNotifier.supported) return;
    void tick() {
      final u = session.state.user;
      if (u != null && u.locShare) LocationService.instance.pushMine(u);
    }

    tick();
    _locTimer = Timer.periodic(const Duration(minutes: 5), (_) => tick());
  }

  Future<void> _askLocationOnce(BuildContext context, AppUser me) async {
    if (me.isDemo || me.locShare || !LocalNotifier.supported) return;
    final p = SharedPreferencesAsync();
    final key = 'loc_asked_${me.id}';
    if (await p.getBool(key) == true) return;
    await p.setBool(key, true);
    if (context.mounted) await askLocationConsent(context, me);
  }

  void stop() {
    _locTimer?.cancel();
    _locTimer = null;
    _uid = null;
    PhoneBridge.instance.stop();
  }
}
