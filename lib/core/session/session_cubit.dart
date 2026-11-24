import 'dart:async';
import 'dart:developer';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../firebase/refs.dart';
import '../models/apartment.dart';
import '../models/app_user.dart';
import '../services/places_repo.dart';
import '../services/recurring_service.dart';
import '../services/users_repo.dart';
import 'prefs.dart';

enum SessionStatus { unknown, loggedOut, loggedIn }

class SessionState {
  final SessionStatus status;
  final AppUser? user;
  final Apartment? apartment;
  final List<SavedAccount> accounts;

  const SessionState({
    this.status = SessionStatus.unknown,
    this.user,
    this.apartment,
    this.accounts = const [],
  });

  SessionState copyWith({
    SessionStatus? status,
    AppUser? user,
    Apartment? apartment,
    bool clearApartment = false,
    List<SavedAccount>? accounts,
  }) => SessionState(
    status: status ?? this.status,
    user: user ?? this.user,
    apartment: clearApartment ? null : (apartment ?? this.apartment),
    accounts: accounts ?? this.accounts,
  );
}

class LoginResult {
  final bool ok;
  final String? errorKey;
  const LoginResult.ok() : ok = true, errorKey = null;
  const LoginResult.fail(this.errorKey) : ok = false;
}

/// Who is using the app right now, kept live from Firestore.
class SessionCubit extends Cubit<SessionState> {
  SessionCubit() : super(const SessionState());

  static const _users = UsersRepo();
  static const _places = PlacesRepo();
  static const _recurring = RecurringService();

  StreamSubscription<AppUser?>? _userSub;
  StreamSubscription<Apartment?>? _aptSub;
  String? _ranRecurringFor;

  AppUser? get user => state.user;

  Future<void> restore() async {
    final accounts = await Prefs.accounts();
    final current = await Prefs.currentUserId();
    if (current == null) {
      emit(SessionState(status: SessionStatus.loggedOut, accounts: accounts));
      return;
    }
    try {
      final u = await _users.byId(current);
      if (u == null || !u.active) {
        await Prefs.setCurrentUserId(null);
        emit(SessionState(status: SessionStatus.loggedOut, accounts: accounts));
        return;
      }
      emit(SessionState(status: SessionStatus.loggedIn, user: u, accounts: accounts));
      _listen(u.id);
    } catch (e) {
      log('restore failed: $e');
      // Offline on first frame: Firestore cache may still serve the user later.
      emit(SessionState(status: SessionStatus.loggedOut, accounts: accounts));
    }
  }

  Future<LoginResult> login(String username) async {
    try {
      final u = await _users.findByUsername(username);
      if (u == null) return const LoginResult.fail('err_user_not_found');
      if (!u.active) return const LoginResult.fail('err_user_disabled');
      await _activate(u);
      return const LoginResult.ok();
    } catch (e) {
      log('login failed: $e');
      return const LoginResult.fail('err_network');
    }
  }

  Future<void> switchTo(SavedAccount a) async {
    final u = await _users.byId(a.userId);
    if (u == null || !u.active) {
      await removeAccount(a.userId);
      return;
    }
    await _activate(u);
  }

  Future<void> _activate(AppUser u) async {
    // v1 users have no apartment: attach them to the legacy apartment.
    var user = u;
    if (user.apartmentId == null && user.role.rank <= UserRole.manager.rank) {
      try {
        await _users.update(user.id, {'apartmentId': Refs.legacyApartmentId});
        user = (await _users.byId(user.id)) ?? user;
      } catch (_) {}
    }
    final accounts = [...state.accounts]..removeWhere((x) => x.userId == user.id);
    accounts.insert(
      0,
      SavedAccount(
        userId: user.id,
        username: user.uniqueName,
        displayName: user.displayName,
        role: user.role.key,
      ),
    );
    await Prefs.saveAccounts(accounts);
    await Prefs.setCurrentUserId(user.id);
    _ranRecurringFor = null;
    emit(SessionState(
      status: SessionStatus.loggedIn,
      user: user,
      accounts: accounts,
    ));
    _listen(user.id);
  }

  void _listen(String uid) {
    _userSub?.cancel();
    _userSub = _users.watch(uid).listen((u) {
      if (u == null || !u.active) {
        logout();
        return;
      }
      final aptChanged = u.apartmentId != state.user?.apartmentId ||
          (state.apartment == null && u.apartmentId != null);
      emit(state.copyWith(user: u));
      if (aptChanged) _listenApartment(u);
    }, onError: (e) => log('user stream: $e'));
    final u = state.user;
    if (u != null) _listenApartment(u);
  }

  void _listenApartment(AppUser u) {
    _aptSub?.cancel();
    final aptId = u.apartmentId;
    if (aptId == null) {
      emit(state.copyWith(clearApartment: true));
      return;
    }
    _aptSub = _places.watchApartment(aptId).listen((a) {
      emit(state.copyWith(apartment: a, clearApartment: a == null));
      if (a != null) _runRecurringOnce(a.id);
    }, onError: (e) => log('apartment stream: $e'));
  }

  Future<void> _runRecurringOnce(String aptId) async {
    if (_ranRecurringFor == aptId) return;
    _ranRecurringFor = aptId;
    final u = state.user;
    if (u == null) return;
    try {
      await _recurring.runDue(apartmentId: aptId, actor: u);
    } catch (e) {
      log('recurring auto-run failed: $e');
    }
  }

  Future<void> logout() async {
    await _userSub?.cancel();
    await _aptSub?.cancel();
    _userSub = null;
    _aptSub = null;
    await Prefs.setCurrentUserId(null);
    emit(SessionState(status: SessionStatus.loggedOut, accounts: state.accounts));
  }

  Future<void> removeAccount(String userId) async {
    final accounts = [...state.accounts]..removeWhere((a) => a.userId == userId);
    await Prefs.saveAccounts(accounts);
    if (state.user?.id == userId) {
      await logout();
    }
    emit(state.copyWith(accounts: accounts));
  }

  @override
  Future<void> close() async {
    await _userSub?.cancel();
    await _aptSub?.cancel();
    return super.close();
  }
}
