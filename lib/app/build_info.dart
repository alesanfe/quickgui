/// Compile-time build identity for early CLI paths (`--version`)
/// that must answer before the Flutter engine, providers or window
/// exist. `version`/`buildNumber` mirror `pubspec.yaml`'s `version:`
/// field — `test/unit/app/build_info_test.dart` fails on drift.
/// Release tooling may inject the channel at build time:
/// `flutter build linux --dart-define=APP_CHANNEL=stable`.
abstract final class BuildInfo {
  static const String version = '2.0.0';
  static const String buildNumber = '1';
  static const String channel = String.fromEnvironment(
    'APP_CHANNEL',
    defaultValue: 'dev',
  );
}
