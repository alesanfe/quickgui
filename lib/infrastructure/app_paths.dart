import 'dart:io';

import 'package:path/path.dart' as p;

/// Application data root: `$XDG_DATA_HOME/quickgui`, or
/// `$XDG_DATA_HOME/quickgui/profiles/<name>` when `QUICKGUI_PROFILE`
/// names a profile (PLAT-06). Prefs, the secrets vault and any other
/// app-owned state live under it, so a profile gets a fully separate
/// configuration (library dirs, tags, secrets) with one env var —
/// `QUICKGUI_PROFILE=work quickgui` is a complete switch.
///
/// The profile name is validated (`[A-Za-z0-9._-]+`, no separators)
/// so a hostile value cannot escape the profiles directory.
String appDataDir({Map<String, String>? env, String? home}) {
  final e = env ?? Platform.environment;
  final xdg =
      e['XDG_DATA_HOME'] ??
      p.join(home ?? e['HOME'] ?? e['USERPROFILE'] ?? '', '.local', 'share');
  final base = p.join(xdg, 'quickgui');
  final profile = e['QUICKGUI_PROFILE'];
  if (profile == null || profile.isEmpty) return base;
  if (!RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(profile)) {
    // Not a directory-safe name — fall back to the default profile
    // rather than writing outside the profiles tree.
    return base;
  }
  return p.join(base, 'profiles', profile);
}

/// Application config root: `$XDG_CONFIG_HOME/quickgui` (profile-aware
/// like [appDataDir]) — a DIFFERENT XDG root than the secrets vault on
/// purpose: a copied data dir alone cannot yield the vault-wrap secret
/// stored here (and vice versa).
String appConfigDir({Map<String, String>? env, String? home}) {
  final e = env ?? Platform.environment;
  final xdg =
      e['XDG_CONFIG_HOME'] ??
      p.join(home ?? e['HOME'] ?? e['USERPROFILE'] ?? '', '.config');
  final base = p.join(xdg, 'quickgui');
  final profile = e['QUICKGUI_PROFILE'];
  if (profile == null ||
      profile.isEmpty ||
      !RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(profile)) {
    return base;
  }
  return p.join(base, 'profiles', profile);
}
