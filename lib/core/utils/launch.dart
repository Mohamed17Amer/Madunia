import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

class Launch {
  Launch._();

  /// Egyptian numbers: 010… → 2010…
  static String intlPhone(String phone) {
    var p = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    if (p.startsWith('+')) p = p.substring(1);
    if (p.startsWith('00')) p = p.substring(2);
    if (p.startsWith('0')) p = '2$p';
    return p;
  }

  static Future<bool> whatsapp(String phone, String message) {
    final uri = Uri.parse(
      'https://wa.me/${intlPhone(phone)}?text=${Uri.encodeComponent(message)}',
    );
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Opens WhatsApp with the text and lets the user pick the chat.
  static Future<bool> whatsappShare(String message) {
    final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(message)}');
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<bool> call(String phone) =>
      launchUrl(Uri(scheme: 'tel', path: phone.trim()));

  static Future<bool> email(String to) =>
      launchUrl(Uri(scheme: 'mailto', path: to.trim()));

  static Future<bool> url(String url, {bool inside = false}) async {
    var u = url.trim();
    if (!u.contains('://')) u = 'https://$u';
    final uri = Uri.parse(u);
    if (inside && (uri.scheme == 'http' || uri.scheme == 'https')) {
      // Inside Madunia (Custom Tab / Safari view); falls back to the browser.
      try {
        if (await launchUrl(uri, mode: LaunchMode.inAppBrowserView)) return true;
      } catch (_) {}
    }
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Opens the phone dialer with a code such as *9*7*010...*50#
  /// (# must be encoded, otherwise the dialer cuts the code there).
  static Future<bool> dial(String code) => launchUrl(Uri.parse('tel:${code.trim().replaceAll('#', '%23')}'));

  static Future<void> copy(String text) =>
      Clipboard.setData(ClipboardData(text: text));
}
