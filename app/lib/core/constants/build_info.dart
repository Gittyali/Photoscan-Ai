/// Build identity, injected at compile time via --dart-define in CI so you can
/// verify at a glance exactly which build is installed (the About screen and the
/// Video Scan home show it). Falls back to "dev" for local runs.
class BuildInfo {
  BuildInfo._();

  static const String id =
      String.fromEnvironment('BUILD_ID', defaultValue: 'dev');
  static const String time =
      String.fromEnvironment('BUILD_TIME', defaultValue: '');

  /// e.g. "a1b2c3d · 2026-08-09 12:46 UTC" (or just "dev" locally).
  static String get label => time.isEmpty ? id : '$id · $time';
}
