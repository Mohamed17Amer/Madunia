import 'dart:developer';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'core/session/session_cubit.dart';
import 'core/session/settings_cubit.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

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
