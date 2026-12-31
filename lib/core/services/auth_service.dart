import 'dart:convert';
import 'dart:developer';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../firebase/refs.dart';
import '../models/app_user.dart';
import 'activity_repo.dart';
import 'device_identity.dart';

/// Result codes of PIN operations (also l10n keys).
class PinError implements Exception {
  final String key;
  /// Firebase's own error code (shown next to the message so a setup
  /// problem can be told apart: operation-not-allowed vs admin-restricted-operation ...).
  final String code;
  const PinError(this.key, [this.code = '']);
  @override
  String toString() => key;
}

/// A refusal from the sign-in server (functions/index.js): [key] is an l10n key.
class ServerError extends PinError {
  final String? userId;
  final int pinVersion;
  const ServerError(super.key, {this.userId, this.pinVersion = 0});
}

/// The sign-in functions are not deployed (yet) or broke: use the old flow.
class ServerMissing implements Exception {
  const ServerMissing();
}

/// Login stays "username first". Firebase Auth runs behind it:
/// - every device gets an anonymous session, so Firestore rules can require
///   `request.auth != null` (see firestore.rules);
/// - an account with a PIN is a Firebase email/password user whose email and
///   password are derived from the user id and the PIN. The user never sees
///   an email or a long password.
///
/// If Anonymous / Email-Password sign-in is not enabled in the Firebase
/// console, the app keeps working as before (PIN screens show "not enabled").
class AuthService {
  const AuthService();
  static const _activity = ActivityRepo();

  static FirebaseAuth get _auth => FirebaseAuth.instance;

  static const minPin = 4;
  static const maxPin = 8;

  static bool validPin(String pin) =>
      RegExp('^[0-9]{$minPin,$maxPin}\$').hasMatch(pin);

  /// Case-safe: Firestore ids are case-sensitive, emails are not.
  static String emailFor(String userId, int version) {
    final hex = utf8.encode(userId).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return 'u$hex.v$version@madunia.app';
  }

  static String _password(String userId, String pin) => 'md1:$pin:$userId';

  // ------------------------------------------------------------ server (v7)
  static FirebaseFunctions get _fn => FirebaseFunctions.instanceFor(region: 'europe-west1');

  static Future<Map<String, dynamic>> _call(String name, Map<String, dynamic> data) async {
    try {
      final r = await _fn
          .httpsCallable(name, options: HttpsCallableOptions(timeout: const Duration(seconds: 25)))
          .call<Object?>(data);
      final m = r.data;
      return m is Map ? Map<String, dynamic>.from(m) : <String, dynamic>{};
    } on FirebaseFunctionsException catch (e) {
      final d = e.details;
      if (d is Map && d['key'] is String) {
        throw ServerError(
          d['key'] as String,
          userId: d['userId']?.toString(),
          pinVersion: (d['pinVersion'] as num?)?.toInt() ?? 0,
        );
      }
      log('function $name: ${e.code} ${e.message}');
      if (e.code == 'not-found' || e.code == 'unimplemented' || e.code == 'internal') {
        throw const ServerMissing();
      }
      if (e.code == 'unavailable' || e.code == 'deadline-exceeded') {
        throw PinError('err_network', e.code);
      }
      throw PinError('err_generic', e.code);
    }
  }

  /// Signs in through the server (device binding + PIN) and returns the user id.
  /// Throws [ServerError] (need_pin, need_device_code, err_pin_wrong ...),
  /// [ServerMissing] or [PinError].
  Future<String> serverLogin({String? userId, String? username, String? pin, String? code}) async {
    final (deviceId, deviceKey) = await DeviceIdentity.get();
    Map<String, dynamic> data() => {
      'userId': ?userId,
      'username': ?username,
      'pin': ?pin,
      'code': ?code,
      'deviceId': deviceId,
      'deviceKey': deviceKey,
      'platform': DeviceIdentity.platform,
    };
    Map<String, dynamic> r;
    try {
      r = await _call('madLogin', data());
    } on ServerError catch (e) {
      if (e.key != 'legacy_pin' || pin == null || e.userId == null) rethrow;
      // A PIN made by an older version: prove it on the old account; the server keeps it.
      await _legacySignIn(e.userId!, e.pinVersion, pin);
      r = await _call('madLogin', data());
    }
    try {
      await _auth.signInWithCustomToken(r['token'] as String);
    } on FirebaseAuthException catch (e) {
      throw PinError(_map(e.code), e.code);
    }
    return r['userId'] as String;
  }

  Future<void> _legacySignIn(String userId, int version, String pin) async {
    try {
      await _auth.signInWithEmailAndPassword(email: emailFor(userId, version), password: _password(userId, pin));
    } on FirebaseAuthException catch (e) {
      throw PinError(_map(e.code), e.code);
    }
  }

  /// Is the PIN right? (Server first, the old email account as fallback.)
  Future<void> checkPin(AppUser u, String pin) async {
    if (!validPin(pin)) throw const PinError('err_pin_format');
    try {
      await _call('madCheckPin', {'pin': pin});
    } on ServerMissing {
      await signInWithPin(u, pin);
    }
  }

  /// A 6-digit code (30 min) that lets [target] open the app on a new device.
  Future<String> issueDeviceCode(AppUser target) async {
    final r = await _call('madIssueDeviceCode', {'userId': target.id});
    return r['code']?.toString() ?? '';
  }

  /// Forgets the devices of [target]. For yourself, this phone stays trusted.
  Future<void> resetDevices(AppUser target, {bool keepThisDevice = true}) async {
    final (deviceId, _) = await DeviceIdentity.get();
    await _call('madResetDevices', {'userId': target.id, if (keepThisDevice) 'keepDeviceId': deviceId});
  }

  /// Waits for the persisted session to load (important on the web).
  Future<void> ready() async {
    try {
      await _auth.authStateChanges().first.timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  /// Makes sure there is *some* Firebase session. Never throws.
  Future<void> ensureSession() async {
    if (_auth.currentUser != null) return;
    try {
      await _auth.signInAnonymously();
    } catch (e) {
      log('anonymous sign-in not available: $e');
    }
  }

  bool isSignedInAs(AppUser u) {
    final cur = _auth.currentUser;
    if (cur == null || cur.isAnonymous) return false;
    if (cur.uid == u.id) return true; // v7 server sign-in
    return (cur.email ?? '').toLowerCase() == emailFor(u.id, u.pinVersion);
  }

  /// Leaves any PIN account and goes back to an anonymous session.
  Future<void> resetToAnonymous() async {
    final cur = _auth.currentUser;
    if (cur != null && !cur.isAnonymous) {
      try {
        await _auth.signOut();
      } catch (_) {}
    }
    await ensureSession();
  }

  Future<void> signInWithPin(AppUser u, String pin) async {
    if (!validPin(pin)) throw const PinError('err_pin_format');
    try {
      await _auth.signInWithEmailAndPassword(
        email: emailFor(u.id, u.pinVersion),
        password: _password(u.id, pin),
      );
    } on FirebaseAuthException catch (e) {
      throw PinError(_map(e.code), e.code);
    }
  }

  /// First PIN for [u]. The caller must be logged in as [u] in the app.
  Future<void> setPin(AppUser u, String pin) async {
    if (!validPin(pin)) throw const PinError('err_pin_format');
    try {
      await _call('madSetPin', {'pin': pin});
      await _activity.log(u.apartmentId, u, 'pin_set', u.displayName);
      return;
    } on ServerMissing {
      // old flow below
    }
    final email = emailFor(u.id, u.pinVersion);
    final password = _password(u.id, pin);
    try {
      final cur = _auth.currentUser;
      if (cur != null && cur.isAnonymous) {
        await cur.linkWithCredential(
          EmailAuthProvider.credential(email: email, password: password),
        );
      } else {
        if (cur != null) await _auth.signOut();
        await _auth.createUserWithEmailAndPassword(email: email, password: password);
      }
    } on FirebaseAuthException catch (e) {
      // A previous attempt may have created the account but not saved the flag.
      if (e.code == 'email-already-in-use' || e.code == 'credential-already-in-use') {
        await signInWithPin(u, pin);
      } else if (e.code == 'admin-restricted-operation' || e.code == 'operation-not-allowed') {
        // Linking the anonymous session can be refused by the project's
        // settings: try a plain email/password account before giving up.
        try {
          await _auth.signOut();
          await _auth.createUserWithEmailAndPassword(email: email, password: password);
        } on FirebaseAuthException catch (e2) {
          if (e2.code == 'email-already-in-use') {
            await signInWithPin(u, pin);
          } else {
            throw PinError(_map(e2.code), e2.code);
          }
        }
      } else {
        throw PinError(_map(e.code), e.code);
      }
    }
    await Refs.user(u.id).set({
      'hasPin': true,
      'pinVersion': u.pinVersion,
      'authUid': _auth.currentUser?.uid,
      'pinSetAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await _activity.log(u.apartmentId, u, 'pin_set', u.displayName);
  }

  Future<void> changePin(AppUser u, String oldPin, String newPin) async {
    if (!validPin(newPin)) throw const PinError('err_pin_format');
    try {
      await _call('madSetPin', {'pin': newPin, 'oldPin': oldPin});
      await _activity.log(u.apartmentId, u, 'pin_changed', u.displayName);
      return;
    } on ServerMissing {
      // old flow below
    }
    final cur = _auth.currentUser;
    if (cur == null || !isSignedInAs(u)) {
      await signInWithPin(u, oldPin);
    }
    try {
      final user = _auth.currentUser!;
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(
          email: emailFor(u.id, u.pinVersion),
          password: _password(u.id, oldPin),
        ),
      );
      await user.updatePassword(_password(u.id, newPin));
    } on FirebaseAuthException catch (e) {
      throw PinError(_map(e.code), e.code);
    }
    await _activity.log(u.apartmentId, u, 'pin_changed', u.displayName);
  }

  /// The owner removes their own PIN (needs the current PIN).
  Future<void> removeOwnPin(AppUser u, String pin) async {
    try {
      await _call('madRemovePin', {'pin': pin});
      await _activity.log(u.apartmentId, u, 'pin_removed', u.displayName);
      return;
    } on ServerMissing {
      // old flow below
    }
    await signInWithPin(u, pin);
    await _clearPin(u);
    await _activity.log(u.apartmentId, u, 'pin_removed', u.displayName);
    await resetToAnonymous();
  }

  /// A manager / owner clears a forgotten PIN. The old auth account is left
  /// unused; the next PIN creates a new one (pinVersion + 1).
  Future<void> resetPinFor(AppUser actor, AppUser target) async {
    try {
      await _call('madResetPin', {'userId': target.id});
    } on ServerMissing {
      await _clearPin(target);
    }
    await _activity.log(target.apartmentId, actor, 'pin_reset', target.displayName);
  }

  Future<void> _clearPin(AppUser u) => Refs.user(u.id).set({
    'hasPin': false,
    'pinVersion': u.pinVersion + 1,
    'authUid': null,
  }, SetOptions(merge: true));

  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } catch (_) {}
  }

  static String _map(String code) => switch (code) {
    'wrong-password' || 'invalid-credential' || 'user-not-found' ||
    'invalid-login-credentials' => 'err_pin_wrong',
    'too-many-requests' => 'err_pin_locked',
    'invalid-custom-token' || 'custom-token-mismatch' => 'err_generic',
    'operation-not-allowed' || 'admin-restricted-operation' => 'err_pin_disabled',
    'network-request-failed' => 'err_network',
    'requires-recent-login' => 'err_pin_wrong',
    _ => 'err_generic',
  };
}
