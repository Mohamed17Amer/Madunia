import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'launch.dart';

/// Pays from inside Madunia (Android): wallet codes run straight away (the
/// network's USSD window appears over the app, no dialer screen) and
/// payment apps open directly. Elsewhere it falls back to the dialer / link.
class PayBridge {
  PayBridge._();
  static const _ch = MethodChannel('madunia/pay');
  static const instapayPackage = 'com.egyptianbanks.instapay';

  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// true when the code ran directly; otherwise the dialer opened with it.
  static Future<bool> ussd(String code) async {
    if (_android) {
      try {
        if (await _ch.invokeMethod<String>('ussd', {'code': code}) == 'called') return true;
      } catch (_) {}
    }
    await Launch.dial(code);
    return false;
  }

  /// Opens the InstaPay app (or its store page when it isn't installed).
  static Future<bool> openInstapay({String link = ''}) async {
    if (link.trim().isNotEmpty) return Launch.url(link);
    if (_android) {
      try {
        await _ch.invokeMethod<String>('openApp', {'package': instapayPackage});
        return true;
      } catch (_) {}
    }
    return Launch.url('https://play.google.com/store/apps/details?id=$instapayPackage');
  }
}
