import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// Face (or fingerprint) login on this device.
///
/// It unlocks the account's PIN, which is kept in the phone's secure storage
/// (Keychain on iOS/macOS, Keystore on Android). The PIN itself still signs in
/// to Firebase, so face login works only for accounts that have a PIN.
/// Not available on the web.
class BiometricService {
  const BiometricService();

  static final _auth = LocalAuthentication();
  static const _storage = FlutterSecureStorage(
    // Legacy macOS keychain: no Keychain-Sharing entitlement needed.
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  static String _key(String userId) => 'bio_pin_$userId';

  Future<bool> isAvailable() async {
    if (kIsWeb) return false;
    try {
      final supported = await _auth.isDeviceSupported();
      if (!supported) return false;
      final types = await _auth.getAvailableBiometrics();
      return types.isNotEmpty;
    } catch (e) {
      log('biometrics check failed: $e');
      return false;
    }
  }

  /// True when the device has biometrics and also shows face as an option.
  Future<bool> hasFace() async {
    if (kIsWeb) return false;
    try {
      return (await _auth.getAvailableBiometrics()).contains(BiometricType.face);
    } catch (_) {
      return false;
    }
  }

  Future<bool> isEnabledFor(String userId) async {
    if (kIsWeb) return false;
    try {
      return await _storage.containsKey(key: _key(userId));
    } catch (_) {
      return false;
    }
  }

  /// Shows the system face / fingerprint prompt.
  Future<bool> authenticate(String reason) async {
    if (kIsWeb) return false;
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } catch (e) {
      log('biometric auth failed: $e');
      return false;
    }
  }

  /// Saves [pin] for [userId] after a successful face check.
  Future<bool> enable(String userId, String pin, String reason) async {
    if (!await authenticate(reason)) return false;
    try {
      await _storage.write(key: _key(userId), value: pin);
      return true;
    } catch (e) {
      log('secure storage write failed: $e');
      return false;
    }
  }

  /// Face check, then returns the saved PIN (or null).
  Future<String?> unlockPin(String userId, String reason) async {
    if (!await isEnabledFor(userId)) return null;
    if (!await authenticate(reason)) return null;
    try {
      return await _storage.read(key: _key(userId));
    } catch (_) {
      return null;
    }
  }

  /// Keeps the saved PIN in sync after "change PIN" (no prompt needed).
  Future<void> updatePinIfEnabled(String userId, String pin) async {
    if (await isEnabledFor(userId)) {
      try {
        await _storage.write(key: _key(userId), value: pin);
      } catch (_) {}
    }
  }

  Future<void> disable(String userId) async {
    if (kIsWeb) return;
    try {
      await _storage.delete(key: _key(userId));
    } catch (_) {}
  }
}
