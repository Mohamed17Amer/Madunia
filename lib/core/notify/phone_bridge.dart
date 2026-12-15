import 'dart:async';

import '../models/records.dart';
import '../services/notifications_repo.dart';
import 'local_notifier.dart';

/// Shows the app's own notifications (bills, payments, maintenance, chat
/// announcements, SOS…) on the phone with sound while the app is open or in
/// the background. Without a server (Cloud Functions) nothing can ring when
/// the app is fully closed.
class PhoneBridge {
  PhoneBridge._();
  static final PhoneBridge instance = PhoneBridge._();

  StreamSubscription<List<AppNotification>>? _sub;
  String? _uid;
  final Set<String> _seen = {};
  bool _primed = false;

  /// [onSpecial] gets notifications that need an action (e.g. location request).
  void start(String uid, {void Function(AppNotification n)? onSpecial}) {
    if (_uid == uid && _sub != null) return;
    stop();
    _uid = uid;
    _sub = const NotificationsRepo().watchFor(uid).listen((list) {
      if (!_primed) {
        // everything already there when the app opened is old news
        _seen.addAll(list.map((n) => n.id));
        _primed = true;
        return;
      }
      for (final n in list) {
        if (_seen.contains(n.id) || n.read) continue;
        _seen.add(n.id);
        onSpecial?.call(n);
        LocalNotifier.instance.show(
          NotifyIds.live + n.id.hashCode.abs() % 900,
          n.title,
          n.body.isEmpty ? n.fromName : n.body,
          channel: n.type == 'sos' ? NotifyChannel.alarm : NotifyChannel.general,
          payload: '/notifications',
        );
      }
    }, onError: (_) {});
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    _uid = null;
    _seen.clear();
    _primed = false;
  }
}
