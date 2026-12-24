// Secret/env injection for spawned engine runs — password env,
// keyring resolution, provision.env passthrough. Same library
// (`part of` automation_providers), extension on the controller.
// `ref` is @protected on Notifier — extension code is not an
// instance member to the analyzer.
// ignore_for_file: invalid_use_of_protected_member
part of 'automation_providers.dart';

extension on AutomationController {
  /// Env carrying the profile's secret into the spawned engine —
  /// null when the profile has no password. `QUICKPROVISION_ORIGIN=gui`
  /// marks the run so `quickprovision list`/audit can attribute it
  /// (AUT-RUN-007). Vars the profile declares in `provision.env` are
  /// resolved from the keyring and injected the same way.
  Future<Map<String, String>?> _secretEnv(
    AutomationProfile profile,
    String? profilePath,
  ) async {
    final env = <String, String>{'QUICKPROVISION_ORIGIN': 'gui'};
    _activeSecrets.clear();
    if (profile.password.isNotEmpty) {
      env[profile.passwordEnvVar] = profile.password;
      _activeSecrets.add(profile.password);
    }
    await _injectCliEnv(env, profilePath);
    return env;
  }

  /// Env for `resume`: injects the keyring password under the env var
  /// name the profile declares — the engine resolves `password_env`
  /// from the profile itself. Falls back to the default var when the
  /// profile can't be read (external/batch profiles).
  Future<Map<String, String>?> _resumeEnv(
    String? secret,
    String? profilePath,
  ) async {
    final env = <String, String>{'QUICKPROVISION_ORIGIN': 'gui'};
    _activeSecrets.clear();
    if (secret != null && secret.isNotEmpty) {
      env[_profilePasswordEnv(profilePath)] = secret;
      _activeSecrets.add(secret);
    }
    await _injectCliEnv(env, profilePath);
    return env;
  }

  /// For each var the profile declares in `[provision] env = [...]`,
  /// look up the user-configured secret (Settings → API keys) in the
  /// keyring and inject it — undeclared or unconfigured vars are
  /// skipped, so secrets only reach runs that asked for them.
  Future<void> _injectCliEnv(
    Map<String, String> env,
    String? profilePath,
  ) async {
    for (final v in _declaredEnvVars(profilePath)) {
      final s = await ref
          .read(automationSecretsProvider)
          .lookupEntry(SecretStore.cliVarAttrs(v));
      if (s != null && s.isNotEmpty) {
        env[v] = s;
        _activeSecrets.add(s);
      }
    }
  }

  /// Reads `env = ["VAR", …]` out of a profile TOML's `[provision]`
  /// table — the same regex-on-file trick as [_profilePasswordEnv],
  /// which keeps external/hand-written profiles working. Scoped to
  /// the table: an `env` array under another section (identity, net,
  /// top-level) must not shadow the provision list — first-match
  /// would pick it.
  List<String> _declaredEnvVars(String? profilePath) {
    if (profilePath == null || profilePath.isEmpty) return const [];
    try {
      final m = RegExp(
        r'\[\s*provision\s*\][^\[]*?^\s*env\s*=\s*\[([^\]]*)\]',
        multiLine: true,
      ).firstMatch(File(profilePath).readAsStringSync());
      if (m == null) return const [];
      return [
        for (final q in RegExp('"([^"]+)"').allMatches(m.group(1)!))
          q.group(1)!,
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Reads `password_env = "VAR"` from a profile TOML — null/empty
  /// yields the default var. Anchored to the line start (same
  /// convention as [_declaredEnvVars]): hand-written profiles may
  /// carry a commented-out assignment that must not win the lookup.
  String _profilePasswordEnv(String? profilePath) {
    const fallback = AutomationProfile.defaultPasswordEnvVar;
    if (profilePath == null || profilePath.isEmpty) return fallback;
    try {
      final m = RegExp(
        r'^\s*password_env\s*=\s*"([^"]+)"',
        multiLine: true,
      ).firstMatch(File(profilePath).readAsStringSync());
      final v = m?.group(1) ?? '';
      return v.isEmpty ? fallback : v;
    } catch (_) {
      return fallback;
    }
  }
}
