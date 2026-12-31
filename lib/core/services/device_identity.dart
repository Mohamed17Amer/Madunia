import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// A random id + secret made once per install, kept in the Keychain / Keystore.
/// The server binds accounts to it (see functions/lib.js `decide`): an account
/// without PIN opens without asking on its own devices, and a new device needs
/// a code from the manager (or the PIN).
class DeviceIdentity {
  DeviceIdentity._();
  static const _storage = FlutterSecureStorage(mOptions: MacOsOptions(usesDataProtectionKeychain: false));
  static const _kId = 'md_device_id';
  static const _kKey = 'md_device_key';
  static (String, String)? _cache;

  static String _random(int bytes) {
    final r = Random.secure();
    return base64Url.encode(List<int>.generate(bytes, (_) => r.nextInt(256))).replaceAll('=', '');
  }

  /// (deviceId, deviceKey)
  static Future<(String, String)> get() async {
    final c = _cache;
    if (c != null) return c;
    String? id;
    String? key;
    try {
      id = await _storage.read(key: _kId);
      key = await _storage.read(key: _kKey);
    } catch (_) {}
    if (id == null || key == null || id.length < 16 || key.length < 32) {
      id = _random(16);
      key = _random(32);
      try {
        await _storage.write(key: _kId, value: id);
        await _storage.write(key: _kKey, value: key);
      } catch (_) {}
    }
    return _cache = (id, key);
  }

  static String get platform {
    if (kIsWeb) return 'web';
    return defaultTargetPlatform.name;
  }
}
