import 'dart:io';

/// Host OS facts for conditional behaviour.
class HostPlatform {
  static bool get isLinux => Platform.isLinux;
  static bool get isMacOS => Platform.isMacOS;
  static bool get isFlatpak =>
      File('/.flatpak-info').existsSync() ||
      Platform.environment.containsKey('FLATPAK_ID');

  /// Display server the desktop session runs on, from
  /// `XDG_SESSION_TYPE` with `WAYLAND_DISPLAY`/`DISPLAY` fallbacks
  /// ('wayland' | 'x11' | 'tty' | other value | '' when headless or
  /// undeterminable). GTK picks its backend automatically — this
  /// reports the *session*, not which GDK backend was selected.
  static String get sessionType => detectSessionType(Platform.environment);

  /// Pure variant of [sessionType] for tests.
  static String detectSessionType(Map<String, String> env) {
    final t = env['XDG_SESSION_TYPE']?.toLowerCase() ?? '';
    if (t.isNotEmpty) return t;
    if ((env['WAYLAND_DISPLAY'] ?? '').isNotEmpty) return 'wayland';
    if ((env['DISPLAY'] ?? '').isNotEmpty) return 'x11';
    return '';
  }
}

/// Returns true if a temporary file can be created in [path].
bool isWritableDirectory(String path) {
  try {
    final probe = Directory(path).createTempSync('.quickgui-write-');
    probe.deleteSync();
    return true;
  } catch (_) {
    return false;
  }
}

/// A sensible writable fallback for the working directory. The app can be
/// started from a read-only location (e.g. an AppImage mount point).
String fallbackWorkingDirectory() {
  final home =
      Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
  if (home != null) return home;
  try {
    return Directory.current.path;
  } on FileSystemException {
    // cwd was deleted under us — callers treat '' as "no usable dir".
    return '';
  }
}
