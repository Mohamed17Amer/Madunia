import 'dart:async';
import 'dart:developer';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../firebase/refs.dart';
import '../models/apartment.dart';
import '../models/app_user.dart';
import '../services/auth_service.dart';
import '../services/biometric_service.dart';
import '../services/places_repo.dart';
import '../services/recurring_service.dart';
import '../services/sub_share_service.dart';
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
  /// Set when a PIN is needed, so the UI can try face login for that account.
  final String? userId;
  const LoginResult.ok() : ok = true, errorKey = null, userId = null;
  const LoginResult.fail(this.errorKey, {this.userId}) : ok = false;

  /// The account has a PIN: ask for it and call again with `pin:`.
  bool get needsPin => errorKey == 'need_pin' || errorKey == 'err_pin_wrong';

  /// New device for an account without PIN: ask for the manager's code, call again with `code:`.
  bool get needsCode =>
      errorKey == 'need_device_code' || errorKey == 'err_device_code_wrong' || errorKey == 'err_device_code_expired';
}

/// Who is using the app right now, kept live from Firestore.
class SessionCubit extends Cubit<SessionState> {
  SessionCubit() : super(const SessionState());

  static const _users = UsersRepo();
  static const _places = PlacesRepo();
  static const _recurring = RecurringService();
  static const _auth = AuthService();
  static const _bio = BiometricService();

  // Local brake on top of Firebase's own throttling.
  final Map<String, int> _wrongPins = {};
  final Map<String, DateTime> _lockedUntil = {};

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
      await _auth.ready();
      await _auth.ensureSession();
      final u = await _users.byId(current);
      if (u != null && !u.hasPin && u.active && !_auth.isSignedInAs(u)) {
        // v7: move the saved account to a server session (binds this device).
        try {
          await _auth.serverLogin(userId: u.id);
        } on ServerError catch (e) {
          log('restore sign-in refused: ${e.key}');
          await Prefs.setCurrentUserId(null);
          emit(SessionState(status: SessionStatus.loggedOut, accounts: accounts));
          return;
        } on ServerMissing {
          // functions not deployed yet: keep the old anonymous session
        } on PinError catch (e) {
          log('restore sign-in offline: ${e.code}'); // offline: carry on from the cache
        }
      }
      if (u != null && u.hasPin && !_auth.isSignedInAs(u)) {
        // PIN session ended (signed out elsewhere / PIN reset): ask again.
        await Prefs.setCurrentUserId(null);
        emit(SessionState(status: SessionStatus.loggedOut, accounts: accounts));
        return;
      }
      if (u == null || !u.active) {
        await Prefs.setCurrentUserId(null);
        emit(SessionState(status: SessionStatus.loggedOut, accounts: accounts));
        return;
      }
      // Face lock: opening the app needs the face / fingerprint of the owner.
      if (u.hasPin && await _bio.isEnabledFor(u.id)) {
        final ok = await _bio.authenticate('افتح مديونية / Unlock Madunia');
        if (!ok) {
          await _auth.resetToAnonymous(); // so the account needs face or PIN again
          await Prefs.setCurrentUserId(null);
          emit(SessionState(status: SessionStatus.loggedOut, accounts: accounts));
          return;
        }
      }
      emit(SessionState(status: SessionStatus.loggedIn, user: u, accounts: accounts));
      _listen(u.id);
    } catch (e) {
      log('restore failed: $e');
      // Offline on first frame: Firestore cache may still serve the user later.
      emit(SessionState(status: SessionStatus.loggedOut, accounts: accounts));
    }
  }

  Future<LoginResult> login(String username, {String? pin, String? code}) async {
    try {
      return await _serverEnter(() => _auth.serverLogin(username: username, pin: pin, code: code));
    } on ServerMissing {
      // functions not deployed yet: old flow
    } catch (e) {
      log('login failed: $e');
      return const LoginResult.fail('err_network');
    }
    try {
      await _auth.ensureSession();
      final u = await _users.findByUsername(username);
      if (u == null) return const LoginResult.fail('err_user_not_found');
      return await _enter(u, pin);
    } catch (e) {
      log('login failed: $e');
      return const LoginResult.fail('err_network');
    }
  }

  Future<LoginResult> switchTo(SavedAccount a, {String? pin, String? code}) async {
    try {
      final r = await _serverEnter(() => _auth.serverLogin(userId: a.userId, pin: pin, code: code));
      if (r.errorKey == 'err_user_not_found' || r.errorKey == 'err_user_disabled') await removeAccount(a.userId);
      return r;
    } on ServerMissing {
      // functions not deployed yet: old flow
    } catch (e) {
      log('switch failed: $e');
      return const LoginResult.fail('err_network');
    }
    try {
      await _auth.ensureSession();
      final u = await _users.byId(a.userId);
      if (u == null || !u.active) {
        await removeAccount(a.userId);
        return const LoginResult.fail('err_user_not_found');
      }
      return await _enter(u, pin);
    } catch (e) {
      log('switch failed: $e');
      return const LoginResult.fail('err_network');
    }
  }

  /// v7: the server checks PIN / device and signs this app in as the user.
  /// Rethrows [ServerMissing] so the caller can fall back to the old flow.
  Future<LoginResult> _serverEnter(Future<String> Function() signIn) async {
    try {
      final id = await signIn();
      final u = await _users.byId(id);
      if (u == null) return const LoginResult.fail('err_user_not_found');
      if (!u.active) return const LoginResult.fail('err_user_disabled');
      await _activate(u);
      return const LoginResult.ok();
    } on ServerError catch (e) {
      return LoginResult.fail(e.key, userId: e.userId);
    } on ServerMissing {
      rethrow;
    } on PinError catch (e) {
      return LoginResult.fail(e.key);
    }
  }

  /// Guest trial: enter the sandbox manager account directly.
  Future<void> enterDemo(AppUser u) async {
    await _auth.resetToAnonymous();
    await _activate(u);
  }

  Future<LoginResult> _enter(AppUser u, String? pin) async {
    if (!u.active) return const LoginResult.fail('err_user_disabled');
    if (u.hasPin) {
      if (!_auth.isSignedInAs(u)) {
        if (pin == null) return LoginResult.fail('need_pin', userId: u.id);
        final until = _lockedUntil[u.id];
        if (until != null && until.isAfter(DateTime.now())) {
          return const LoginResult.fail('err_pin_locked');
        }
        try {
          await _auth.signInWithPin(u, pin);
          _wrongPins.remove(u.id);
        } on PinError catch (e) {
          if (e.key == 'err_pin_wrong') {
            final n = (_wrongPins[u.id] ?? 0) + 1;
            _wrongPins[u.id] = n;
            if (n >= 5) {
              _wrongPins.remove(u.id);
              _lockedUntil[u.id] = DateTime.now().add(const Duration(minutes: 1));
              return const LoginResult.fail('err_pin_locked');
            }
          }
          return LoginResult.fail(e.key, userId: u.id);
        }
      }
    } else {
      // An account without PIN must not keep someone else's PIN session.
      await _auth.resetToAnonymous();
    }
    await _activate(u);
    return const LoginResult.ok();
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
      SubShareService.watch(state.user, a);
      if (a != null) _runRecurringOnce(a.id);
      if (a != null) _runSubShareOnce(a);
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

  String? _ranSubShareFor;
  Future<void> _runSubShareOnce(Apartment a) async {
    final key = '${a.id}/${DateTime.now().month}';
    if (_ranSubShareFor == key) return;
    _ranSubShareFor = key;
    final u = state.user;
    if (u == null) return;
    try {
      await const SubShareService().runDue(apt: a, actor: u);
    } catch (e) {
      log('subscription share failed: $e');
    }
  }

  Future<void> logout() async {
    SubShareService.watch(null, null);
    await _userSub?.cancel();
    await _aptSub?.cancel();
    _userSub = null;
    _aptSub = null;
    await Prefs.setCurrentUserId(null);
    await _auth.resetToAnonymous();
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
