import 'dart:io';

import 'package:path/path.dart' as p;

/// PLAT-03: freedesktop autostart entry for Quickgui itself —
/// `~/.config/autostart/quickgui.desktop`. The file's existence is the
/// single source of truth so an externally-deleted entry never leaves
/// the toggle lying. Flatpak sandboxes need the background portal
/// instead; this covers native installs and dev runs (resolved
/// executable path).
class AppAutostart {
  const AppAutostart({this.home});

  /// Overridable home dir for tests.
  final String? home;

  File get _file {
    final h =
        home ??
        Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '';
    return File(p.join(h, '.config', 'autostart', 'quickgui.desktop'));
  }

  bool get isEnabled => _file.existsSync();

  /// Write (or refresh) the autostart entry pointing at the running
  /// binary. `X-GNOME-Autostart-enabled` honours every mainstream DE.
  Future<void> enable() async {
    final f = _file;
    await f.parent.create(recursive: true);
    await f.writeAsString(
      '[Desktop Entry]\n'
      'Type=Application\n'
      'Name=Quickgui\n'
      'Comment=An elegant virtual machine manager for the desktop\n'
      'Exec=${Platform.resolvedExecutable}\n'
      'Icon=quickgui\n'
      'Terminal=false\n'
      'X-GNOME-Autostart-enabled=true\n',
    );
  }

  Future<void> disable() async {
    final f = _file;
    if (f.existsSync()) await f.delete();
  }

  Future<void> setEnabled(bool value) => value ? enable() : disable();
}
