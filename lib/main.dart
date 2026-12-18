import 'dart:developer';
import 'dart:ui';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'core/session/session_cubit.dart';
import 'core/session/settings_cubit.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Android reads its own config from google-services.json (it matches the
  // package name com.amerandmannonaapps.madunia); the others use firebase_options.
  final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  await Firebase.initializeApp(options: android ? null : DefaultFirebaseOptions.currentPlatform);
  await _crashReports();
  await _appCheck();

  // Offline cache: the app keeps working on a weak connection and syncs later.
  try {
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );
  } catch (e) {
    if (kDebugMode) log('firestore settings: $e');
  }

  await initializeDateFormatting('ar');
  await initializeDateFormatting('en');

  final settings = SettingsCubit();
  await settings.load();
  final session = SessionCubit();
  // restore() runs after the first frame so the splash shows immediately.
  WidgetsBinding.instance.addPostFrameCallback((_) => session.restore());

  runApp(MaduniaApp(session: session, settings: settings));
}

bool get _mobile => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

/// Crashlytics: every crash (Flutter or native) reaches Firebase Console ←
/// Crashlytics with the exact line and the phone model. Off in debug builds.
Future<void> _crashReports() async {
  if (!_mobile) return;
  try {
    await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(!kDebugMode);
    FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
    PlatformDispatcher.instance.onError = (error, stack) {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
      return true;
    };
  } catch (e) {
    if (kDebugMode) log('crashlytics: $e');
  }
}

/// App Check: Firebase only answers the real app (Play Integrity / DeviceCheck).
/// Debug builds use a debug token (printed in the log — add it in Firebase
/// Console ← App Check ← Manage debug tokens). Not enforced until turned on
/// in the console, so nothing breaks before that.
Future<void> _appCheck() async {
  if (!_mobile) return;
  try {
    await FirebaseAppCheck.instance.activate(
      providerAndroid: kDebugMode ? const AndroidDebugProvider() : const AndroidPlayIntegrityProvider(),
      providerApple: kDebugMode ? const AppleDebugProvider() : const AppleDeviceCheckProvider(),
    );
  } catch (e) {
    if (kDebugMode) log('app check: $e');
  }
}
