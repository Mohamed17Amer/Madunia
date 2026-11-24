import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/models/records.dart';
import '../../core/services/notifications_repo.dart';

class InboxState {
  final List<AppNotification> items;
  final AppNotification? fresh; // arrived while the app is open
  const InboxState({this.items = const [], this.fresh});
  int get unread => items.where((n) => !n.read).length;
}

/// Live notifications of the signed-in user.
class InboxCubit extends Cubit<InboxState> {
  final String userId;
  InboxCubit(this.userId) : super(const InboxState()) {
    if (userId.isNotEmpty) {
      _sub = const NotificationsRepo().watchFor(userId).listen(_onData, onError: (_) {});
    }
  }

  StreamSubscription<List<AppNotification>>? _sub;
  final _seen = <String>{};
  bool _first = true;

  void _onData(List<AppNotification> list) {
    AppNotification? fresh;
    if (_first) {
      _seen.addAll(list.map((e) => e.id));
      _first = false;
    } else {
      for (final n in list) {
        if (_seen.add(n.id) && !n.read) fresh ??= n;
      }
    }
    emit(InboxState(items: list, fresh: fresh));
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}
