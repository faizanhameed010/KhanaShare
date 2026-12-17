/// Compile-time environment. Select with `--dart-define=APP_ENV=demo|prod`.
///
/// Because [AppEnv.current] is a `const`, code guarded by `AppEnv.isDemo`
/// is tree-shaken out of prod release builds — emulator hosts can never be
/// selected in production (brief §18, AT-22).
enum AppEnv {
  demo,
  prod;

  static const String _raw = String.fromEnvironment(
    'APP_ENV',
    defaultValue: 'demo',
  );

  static const AppEnv current = _raw == 'prod' ? AppEnv.prod : AppEnv.demo;

  static const bool isDemo = _raw != 'prod';

  /// Emulator host override, e.g. LAN IP for a physical device.
  /// Android emulator default is 10.0.2.2, iOS simulator uses localhost.
  static const String emulatorHostOverride = String.fromEnvironment(
    'EMULATOR_HOST',
  );

  /// Firebase project id used with the local Emulator Suite.
  static const String demoProjectId = 'demo-khanashare';
}
