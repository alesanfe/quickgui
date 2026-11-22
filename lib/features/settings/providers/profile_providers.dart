import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:quickgui/infrastructure/app_paths.dart';

/// Active profile plus the on-disk profile list (PLAT-06). Read once —
/// the set only changes through a relaunch anyway.
final profileProvider = Provider<({String? active, List<String> names})>((ref) {
  final active = Platform.environment['QUICKGUI_PROFILE'];
  // Profiles always live under the *base* root: `profiles/` next to
  // the default data — when a profile is active, appDataDir() is
  // already inside one, so its parent IS the profiles directory.
  final base = (active == null || active.isEmpty)
      ? Directory(p.join(appDataDir(), 'profiles'))
      : Directory(p.dirname(appDataDir()));
  final names = <String>[
    if (base.existsSync())
      for (final e in base.listSync())
        if (e is Directory) e.path.split(Platform.pathSeparator).last,
  ]..sort();
  return (
    active: (active != null && active.isNotEmpty) ? active : null,
    names: names,
  );
});

/// Switches to `profile` (null = default) by relaunching the app with
/// the adjusted `QUICKGUI_PROFILE`. Overridable in tests — the real
/// path spawns a detached copy then exits.
final profileSwitchProvider = Provider<Future<void> Function(String?)>(
  (ref) => (profile) async {
    final env = Map<String, String>.of(Platform.environment);
    if (profile == null) {
      env.remove('QUICKGUI_PROFILE');
    } else {
      env['QUICKGUI_PROFILE'] = profile;
    }
    await Process.start(
      Platform.resolvedExecutable,
      const [],
      environment: env,
      mode: ProcessStartMode.detached,
    );
    exit(0);
  },
);
