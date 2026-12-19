import 'package:flutter/foundation.dart';

enum AppEnv {
  demo,
  staging,
  prod;

  static const String _raw = String.fromEnvironment(
    'APP_ENV',
    defaultValue: kReleaseMode ? '' : 'demo',
  );

  static const AppEnv current = _raw == 'prod'
      ? AppEnv.prod
      : _raw == 'staging'
      ? AppEnv.staging
      : AppEnv.demo;
  static const bool isDemo = _raw == 'demo';
  static void validate() {
    if (!['demo', 'staging', 'prod'].contains(_raw)) {
      throw StateError('Set APP_ENV explicitly to demo, staging or prod.');
    }
  }

  /// Emulator host override, e.g. LAN IP for a physical device.
  /// Android emulator default is 10.0.2.2, iOS simulator uses localhost.
  static const String emulatorHostOverride = String.fromEnvironment(
    'EMULATOR_HOST',
  );

  /// Firebase project id used with the local Emulator Suite.
  static const String demoProjectId = 'demo-khanashare';
}
