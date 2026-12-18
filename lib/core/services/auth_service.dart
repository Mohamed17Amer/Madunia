import 'dart:convert';
import 'dart:developer';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../firebase/refs.dart';
import '../models/app_user.dart';
import 'activity_repo.dart';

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
    await signInWithPin(u, pin);
    await _clearPin(u);
    await _activity.log(u.apartmentId, u, 'pin_removed', u.displayName);
    await resetToAnonymous();
  }

  /// A manager / owner clears a forgotten PIN. The old auth account is left
  /// unused; the next PIN creates a new one (pinVersion + 1).
  Future<void> resetPinFor(AppUser actor, AppUser target) async {
    await _clearPin(target);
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
    'operation-not-allowed' || 'admin-restricted-operation' => 'err_pin_disabled',
    'network-request-failed' => 'err_network',
    'requires-recent-login' => 'err_pin_wrong',
    _ => 'err_generic',
  };
}
