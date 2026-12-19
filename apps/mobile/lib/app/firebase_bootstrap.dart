import 'dart:io' show Platform;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import '../core/config/app_env.dart';
import '../firebase_options.dart';

/// Region must match `setGlobalOptions` in functions/src/index.ts.
const String functionsRegion = 'asia-south1';

FirebaseApp get appFirebase =>
    AppEnv.isDemo ? Firebase.app(AppEnv.demoProjectId) : Firebase.app();

FirebaseAuth get appAuth => FirebaseAuth.instanceFor(app: appFirebase);
FirebaseFirestore get appFirestore =>
    FirebaseFirestore.instanceFor(app: appFirebase);
FirebaseStorage get appStorage => FirebaseStorage.instanceFor(app: appFirebase);
FirebaseFunctions get appFunctions =>
    FirebaseFunctions.instanceFor(app: appFirebase, region: functionsRegion);

/// Initializes Firebase for the selected environment.
Future<void> bootstrapFirebase() async {
  AppEnv.validate();
  if (AppEnv.isDemo) {
    // Native startup may already have registered a production default app.
    await Firebase.initializeApp(
      name: AppEnv.demoProjectId,
      options: _demoOptions(),
    );
    await _connectEmulators();
  } else if (AppEnv.current == AppEnv.staging) {
    // Use the staging native plist / google-services.json supplied by the build.
    const expected = String.fromEnvironment('STAGING_PROJECT_ID');
    if (expected.isEmpty ||
        expected == DefaultFirebaseOptions.currentPlatform.projectId) {
      throw StateError('Staging requires a distinct STAGING_PROJECT_ID.');
    }
    final app = await Firebase.initializeApp();
    if (app.options.projectId != expected) {
      throw StateError('Staging configuration mismatch.');
    }
    await FirebaseAppCheck.instance.activate();
  } else {
    final options = DefaultFirebaseOptions.currentPlatform;
    final app = await Firebase.initializeApp(options: options);
    if (app.options.projectId != options.projectId ||
        app.options.appId != options.appId) {
      throw StateError(
        'Native Firebase configuration does not match this build.',
      );
    }
    await FirebaseAppCheck.instance.activate();
  }
}

FirebaseOptions _demoOptions() {
  // Placeholder values: emulators accept any api key / app id for demo-* projects.
  // FirebaseCore/Installations on iOS validates the `:ios:` appId and 39-char `AIza...` apiKey format.
  const demoApiKey = 'AIzaSyDemoKhanaShareEmulatorKey00000000';
  if (!kIsWeb && Platform.isIOS) {
    return const FirebaseOptions(
      apiKey: demoApiKey,
      appId: '1:000000000000:ios:0000000000000000000000',
      messagingSenderId: '000000000000',
      projectId: AppEnv.demoProjectId,
      storageBucket: '${AppEnv.demoProjectId}.appspot.com',
      iosBundleId: 'pk.khanashare.khanaShare',
    );
  }
  return const FirebaseOptions(
    apiKey: demoApiKey,
    appId: '1:000000000000:android:0000000000000000000000',
    messagingSenderId: '000000000000',
    projectId: AppEnv.demoProjectId,
    storageBucket: '${AppEnv.demoProjectId}.appspot.com',
  );
}

String emulatorHost() {
  if (AppEnv.emulatorHostOverride.isNotEmpty) {
    return AppEnv.emulatorHostOverride;
  }
  if (!kIsWeb && Platform.isAndroid) return '10.0.2.2';
  return 'localhost';
}

Future<void> _connectEmulators() async {
  final host = emulatorHost();
  await appAuth.useAuthEmulator(host, 9099);
  appFirestore.useFirestoreEmulator(host, 8080);
  appFunctions.useFunctionsEmulator(host, 5001);
  await appStorage.useStorageEmulator(host, 9199);
  debugPrint(
    '[KhanaShare] DEMO mode — connected to Firebase emulators at $host',
  );
}
