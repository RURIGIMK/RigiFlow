import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/settings/app_settings.dart';
import 'firebase_options.dart';

const kUsePlayIntegrity = bool.fromEnvironment('PLAY_INTEGRITY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // .env holds optional keys (RAPIDAPI_KEY). A missing or empty file must
  // not stop the app from starting.
  try {
    await dotenv.load(fileName: '.env', isOptional: true);
  } catch (_) {}

  // Firebase enforces App Check for AI Logic. Play Integrity only trusts
  // apps installed from Google Play, so sideloaded builds use the debug
  // provider: register this phone's debug token once in the Firebase
  // console (Settings → Check AI connection explains how). Build with
  // --dart-define=PLAY_INTEGRITY=true once RigiFlow ships on Play.
  await FirebaseAppCheck.instance.activate(
    androidProvider: kUsePlayIntegrity ? AndroidProvider.playIntegrity : AndroidProvider.debug,
    appleProvider: kReleaseMode ? AppleProvider.appAttest : AppleProvider.debug,
  );

  final prefs = await SharedPreferences.getInstance();
  runApp(ProviderScope(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    child: const RigiFlowApp(),
  ));
}
