import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// Navigation without duplicates.
extension SafeNav on BuildContext {
  String get _here => GoRouter.of(this).routerDelegate.currentConfiguration.uri.toString();

  /// Opens [location] on top — unless that exact page is already showing,
  /// so double taps never stack the same page twice.
  Future<T?> open<T extends Object?>(String location, {Object? extra}) {
    if (_here == location) return Future<T?>.value();
    return push<T>(location, extra: extra);
  }

  /// Replaces the current page (back goes to where the person came from),
  /// for jumps that should not pile up, e.g. search result → page.
  void swap(String location) {
    if (_here == location) return;
    pushReplacement(location);
  }
}

extension SafeRouterNav on GoRouter {
  Future<T?> open<T extends Object?>(String location) {
    if (routerDelegate.currentConfiguration.uri.toString() == location) return Future<T?>.value();
    return push<T>(location);
  }
}
