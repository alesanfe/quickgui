/// Declarative machine description the user edits in the Automation
/// page — serialised to the TOML profile `quickprovision run` consumes.
///
/// Field names mirror tools/quickprovision's Profile struct: only the
/// sections the engine reads are emitted, and empty values are omitted
/// so the engine's own defaults apply.

library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'automation_profile_checks.dart';
import 'automation_profile_provision.dart';

export 'automation_profile_checks.dart';
export 'automation_profile_provision.dart';

class AutomationProfile {
  const AutomationProfile({
    required this.os,
    required this.release,
    this.edition = '',
    this.arch = 'amd64',
    this.name = '',
    this.description = '',
    this.cpus = 2,
    this.ram = '4G',
    this.diskSize = '32G',
    this.hostname = '',
    this.username = 'dev',
    this.password = '',
    this.passwordEnvVar = defaultPasswordEnvVar,
    this.sshAuthorizedKeys = const [],
    this.sshKeyFile = '',
    this.allowPwAuth = true,
    this.autologin = false,
    this.lang = '',
    this.timezone = '',
    this.keyboard = '',
    this.boot = '',
    this.sshPort = 0,
    this.allowVisualInstall = false,
    this.provider = '',
    this.sshTimeoutMin = 30,
    this.installTimeoutMin = 45,
    this.recheckIntervalMin = 0,
    this.repairApprove = false,
    this.packages = const [],
    this.services = const [],
    this.purposes = const [],
    this.env = const [],
    this.users = const [],
    this.sysctl = const {},
    this.files = const [],
    this.commands = const [],
    this.checks = const [],
    this.shutdown = true,
    this.snapshot = 'prepared',
    this.scrub = false,
  });

  final String os;
  final String release;
  final String edition;
  final String arch;

  /// Profile name — also the default hostname seed.
  final String name;
  final String description;

  final int cpus;
  final String ram;
  final String diskSize;

  /// Default env var the engine reads the password from.
  static const defaultPasswordEnvVar = 'QUICKGUI_AUTOMATION_PASSWORD';

  /// Env var the engine resolves `password_env` from — the GUI
  /// injects the keyring value under this name, so it must stay a
  /// valid shell identifier (`[A-Za-z_][A-Za-z0-9_]*`).
  final String passwordEnvVar;

  final String hostname;
  final String username;

  /// ONB-02 credentials — password enables allow_pw_auth (key-only
  /// auth stays the default); authorized keys are literal `ssh-ed25519
  /// AAAA…` lines, sshKeyFile points at a private key the engine
  /// installs instead.
  final String password;
  final List<String> sshAuthorizedKeys;
  final String sshKeyFile;

  /// AUT-FRM-003: password SSH login stays an explicit choice — only
  /// meaningful together with [password]; key-only auth remains the
  /// recommended default when no password is set.
  final bool allowPwAuth;

  /// `identity.autologin` — the detected display manager signs the
  /// identity user straight into a graphical session at boot, so the
  /// VM opens on a desktop rather than a login screen. Linux DMs
  /// autologin without a password; Windows also seeds DefaultPassword
  /// from [password].
  final bool autologin;
  final String lang;
  final String timezone;

  /// X11 keyboard layout (`es`, `us`, …) — empty keeps the image default.
  final String keyboard;

  /// Firmware: `efi`, `legacy` or `secure`; empty keeps the engine
  /// default. `legacy` exists for installers whose UEFI path fails
  /// (e.g. distros without ESP-aware partitioning).
  final String boot;

  /// 0 = let the engine assign a free hostfwd port.
  final int sshPort;

  /// AUT-FRM-002: when the unattended install fails, fall back to the
  /// provider's interactive installer instead of aborting.
  final bool allowVisualInstall;

  /// Provider id (`nocloud-image`, `ubuntu-autoinstall`); empty = auto.
  final String provider;
  final int sshTimeoutMin;
  final int installTimeoutMin;

  /// `automation.recheck_interval_min` — >0 asks the app to re-run
  /// `quickprovision reconfigure` on the running VM at this cadence
  /// to catch environment degradation. Session-scoped: the watch
  /// lives in this process and stops when Quickgui closes — it is
  /// not a persisted schedule. 0 = verify once at provisioning end.
  final int recheckIntervalMin;

  /// `automation.repair_approve` — true pre-approves the confirm-
  /// gated repair levels (`safe-confirm` + `privileged-confirm`) so
  /// the engine runs them without a confirmation step;
  /// `manual-only` repairs are never auto-run either way.
  final bool repairApprove;

  final List<String> packages;
  final List<String> services;

  /// `provision.purposes` — development-environment roles the engine
  /// expands at load: each splices its packages, install-if-absent
  /// toolchain commands, resource floors and `<purpose>-`-prefixed
  /// smoke checks into the profile. Toolchain installs are idempotent
  /// (`command -v x || install`), so a rerun only fixes what's absent.
  final List<String> purposes;

  /// `provision.env` — host env var names exported into every
  /// provision command. The ONLY channel for API keys/secrets:
  /// values resolve from the runner's environment at run time, never
  /// land in TOML, argv or `ps`.
  final List<String> env;

  /// `[[provision.users]]` — extra accounts created idempotently
  /// (probe `id` first), each with optional groups/shell/sudoers and
  /// its own authorized_keys line.
  final List<ProvisionUser> users;

  /// `[provision.sysctl]` — kernel parameters written sorted into
  /// /etc/sysctl.d/99-quickprovision.conf and applied immediately.
  final Map<String, String> sysctl;

  /// AUT-FILE-001: host files copied into the guest (source must be
  /// a host path; destination a guest-absolute path — the engine
  /// validates both, octal mode and duplicate destinations).
  final List<ProvisionFile> files;

  /// AUT-CMD-001: named commands run over SSH after provisioning —
  /// `name` is the event/log identity, `as` the privilege drop
  /// (`root`, empty = the SSH user).
  final List<ProvisionCommand> commands;
  final List<AutomationCheck> checks;

  final bool shutdown;
  final String snapshot;

  /// `finalize.scrub` — golden-image hygiene between verify and
  /// shutdown: machine-id wipe, SSH host-key regen unit, package
  /// cache/logs/tmp cleanup, cloud-init clean. Every clone of the
  /// sealed image gets a unique identity.
  final bool scrub;

  /// Filename-safe slug for the generated profile file.
  String get slug => slugify(name.isNotEmpty ? name : '$os-$release');

  /// Same transform as [slug], exposed so resume-time lookups (which
  /// only have the run's profile name, not the profile object) derive
  /// the identical secret-store key.
  static String slugify(String raw) {
    final base = raw.toLowerCase();
    final b = StringBuffer();
    for (final r in base.runes) {
      final c = String.fromCharCode(r);
      if (RegExp('[a-z0-9-]').hasMatch(c)) {
        b.write(c);
      } else if (c == '_' || c == ' ' || c == '.') {
        b.write('-');
      }
    }
    final s = b.toString().replaceAll(RegExp('-+'), '-');
    final stem = s.replaceAll(RegExp(r'^-|-$'), '');
    if (stem.isNotEmpty || raw.isEmpty) return stem;
    // All-symbol input sanitises to nothing — distinct names would
    // collide on '' (same .toml path, same keyring slot, lost
    // passwords on resume). Hash the WHOLE name: the previous
    // first-16-runes hex prefix truncated at 48 chars collapsed
    // names sharing a long symbol prefix into one slug. sha256 is
    // deterministic and slugify-stable (hex output is already a
    // valid slug).
    final hex = sha256.convert(utf8.encode(raw)).toString();
    return 'x${hex.substring(0, 16)}';
  }

  /// TOML escaping for basic strings — control chars and quotes must
  /// not break the engine's parser even for hostile input.
  // TOML basic strings must escape `"`, `\` and control chars
  // U+0000–U+0008, U+000A–U+001F, U+007F — tab (U+0009) may appear
  // literally but escaping it is also valid. Anything left raw makes
  // the engine's TOML parser reject the whole profile.
  static String _q(String v) {
    const named = {
      0x08: r'\b',
      0x09: r'\t',
      0x0a: r'\n',
      0x0c: r'\f',
      0x0d: r'\r',
      0x22: r'\"',
      0x5c: r'\\',
    };
    final b = StringBuffer('"');
    for (final r in v.runes) {
      final esc = named[r];
      if (esc != null) {
        b.write(esc);
      } else if (r < 0x20 || r == 0x7f) {
        b.write('\\u${r.toRadixString(16).padLeft(4, '0')}');
      } else {
        b.writeCharCode(r);
      }
    }
    b.write('"');
    return b.toString();
  }

  static String _arr(List<String> items) => '[${items.map(_q).join(', ')}]';

  /// The TOML document quickprovision loads. `[automation]` is only emitted
  /// when it carries a non-default value; verify checks become
  /// `[[verify]]` tables in declaration order.
  String toToml() {
    final b = StringBuffer()
      ..writeln('[profile]')
      ..writeln('name = ${_q(name.isNotEmpty ? name : slug)}');
    if (description.isNotEmpty) {
      b.writeln('description = ${_q(description)}');
    }
    b
      ..writeln()
      ..writeln('[system]')
      ..writeln('os = ${_q(os)}')
      ..writeln('release = ${_q(release)}');
    if (edition.isNotEmpty) b.writeln('edition = ${_q(edition)}');
    b.writeln('arch = ${_q(arch)}');
    b
      ..writeln()
      ..writeln('[machine]')
      ..writeln('cpus = $cpus')
      ..writeln('ram = ${_q(ram)}')
      ..writeln('disk_size = ${_q(diskSize)}');
    if (sshPort > 0) b.writeln('ssh_port = $sshPort');
    if (boot.isNotEmpty) b.writeln('boot = ${_q(boot)}');
    b
      ..writeln('[identity]')
      // Empty stays empty: attach runs must not rename a foreign VM —
      // the engine only defaults hostname when installing.
      ..writeln('hostname = ${_q(hostname)}')
      ..writeln('username = ${_q(username)}');
    if (password.isNotEmpty) {
      // GUEST-06: never write the secret — the engine resolves the
      // named env var at run time (the Secret Service value is
      // injected into the process environment by the caller).
      b.writeln('password_env = ${_q(passwordEnvVar)}');
    }
    if (sshAuthorizedKeys.isNotEmpty) {
      b.writeln('ssh_authorized_keys = ${_arr(sshAuthorizedKeys)}');
    }
    if (sshKeyFile.isNotEmpty) b.writeln('ssh_key_file = ${_q(sshKeyFile)}');
    b.writeln('allow_pw_auth = ${password.isNotEmpty && allowPwAuth}');
    if (autologin) b.writeln('autologin = true');
    if (lang.isNotEmpty || timezone.isNotEmpty || keyboard.isNotEmpty) {
      b
        ..writeln()
        ..writeln('[locale]');
      if (lang.isNotEmpty) b.writeln('lang = ${_q(lang)}');
      if (timezone.isNotEmpty) b.writeln('timezone = ${_q(timezone)}');
      if (keyboard.isNotEmpty) b.writeln('keyboard = ${_q(keyboard)}');
    }
    b
      ..writeln()
      ..writeln('[automation]');
    if (provider.isNotEmpty) b.writeln('provider = ${_q(provider)}');
    if (allowVisualInstall) b.writeln('allow_visual_install = true');
    b.writeln('ssh_timeout_min = $sshTimeoutMin');
    if (installTimeoutMin != 45) {
      b.writeln('install_timeout_min = $installTimeoutMin');
    }
    if (recheckIntervalMin > 0) {
      b.writeln('recheck_interval_min = $recheckIntervalMin');
    }
    if (repairApprove) {
      b.writeln('repair_approve = ["safe-confirm", "privileged-confirm"]');
    }
    if (packages.isNotEmpty ||
        services.isNotEmpty ||
        purposes.isNotEmpty ||
        env.isNotEmpty ||
        users.isNotEmpty ||
        sysctl.isNotEmpty ||
        files.isNotEmpty ||
        commands.isNotEmpty) {
      b
        ..writeln()
        ..writeln('[provision]');
      if (packages.isNotEmpty) b.writeln('packages = ${_arr(packages)}');
      if (services.isNotEmpty) b.writeln('services = ${_arr(services)}');
      if (purposes.isNotEmpty) b.writeln('purposes = ${_arr(purposes)}');
      if (env.isNotEmpty) b.writeln('env = ${_arr(env)}');
      for (final u in users) {
        b
          ..writeln()
          ..writeln('[[provision.users]]')
          ..writeln('name = ${_q(u.name)}');
        if (u.shell.isNotEmpty) b.writeln('shell = ${_q(u.shell)}');
        if (u.groups.isNotEmpty) b.writeln('groups = ${_arr(u.groups)}');
        if (u.sudo) b.writeln('sudo = true');
        if (u.key.isNotEmpty) b.writeln('key = ${_q(u.key)}');
      }
      if (sysctl.isNotEmpty) {
        b
          ..writeln()
          ..writeln('[provision.sysctl]');
        // Sorted — the artifact lands deterministic in the profile.
        for (final k in sysctl.keys.toList()..sort()) {
          b.writeln('${_q(k)} = ${_q(sysctl[k]!)}');
        }
      }
      for (final f in files) {
        b
          ..writeln()
          ..writeln('[[provision.files]]')
          ..writeln('source = ${_q(f.source)}')
          ..writeln('destination = ${_q(f.destination)}');
        if (f.mode.isNotEmpty) b.writeln('mode = ${_q(f.mode)}');
        if (f.owner.isNotEmpty) b.writeln('owner = ${_q(f.owner)}');
      }
      for (final c in commands) {
        b
          ..writeln()
          ..writeln('[[provision.commands]]')
          ..writeln('name = ${_q(c.name)}')
          ..writeln('run = ${_q(c.run)}');
        if (c.asUser.isNotEmpty) b.writeln('as = ${_q(c.asUser)}');
        if (c.platforms.isNotEmpty) {
          b.writeln('platforms = [${c.platforms.map(_q).join(', ')}]');
        }
        if (c.reboot) b.writeln('reboot = true');
      }
    }
    for (final c in checks) {
      b
        ..writeln()
        ..writeln('[[verify]]')
        ..writeln('name = ${_q(c.name)}');
      if (c.type != 'command') {
        b.writeln('type = ${_q(c.type)}');
      }
      // type="preset" markers carry only the preset name — every
      // other field belongs to the expanded engine-side graph.
      if (c.type == 'preset') continue;
      if (c.run.isNotEmpty) b.writeln('run = ${_q(c.run)}');
      if (c.service.isNotEmpty) b.writeln('service = ${_q(c.service)}');
      if (c.state.isNotEmpty) b.writeln('state = ${_q(c.state)}');
      if (c.path.isNotEmpty) b.writeln('path = ${_q(c.path)}');
      if (c.contains.isNotEmpty) b.writeln('contains = ${_q(c.contains)}');
      if (c.mode.isNotEmpty) b.writeln('mode = ${_q(c.mode)}');
      if (c.host.isNotEmpty) b.writeln('host = ${_q(c.host)}');
      if (c.port > 0) b.writeln('port = ${c.port}');
      if (c.url.isNotEmpty) b.writeln('url = ${_q(c.url)}');
      if (c.package.isNotEmpty) b.writeln('package = ${_q(c.package)}');
      if (c.process.isNotEmpty) b.writeln('process = ${_q(c.process)}');
      if (c.bin.isNotEmpty) b.writeln('bin = ${_q(c.bin)}');
      if (c.derive.isNotEmpty) b.writeln('derive = ${_q(c.derive)}');
      if (c.metric.isNotEmpty) b.writeln('metric = ${_q(c.metric)}');
      if (c.op.isNotEmpty) b.writeln('op = ${_q(c.op)}');
      // Non-finite doubles (NaN/±Infinity — double.tryParse accepts
      // 'nan'/'inf') are not valid TOML floats; the engine would
      // reject the whole profile.
      if (c.metricValue != 0 && c.metricValue.isFinite) {
        b.writeln('value = ${c.metricValue}');
      }
      if (c.platforms.isNotEmpty) {
        b.writeln('platforms = [${c.platforms.map(_q).join(', ')}]');
      }
      if (c.expect.isNotEmpty) b.writeln('expect = ${_q(c.expect)}');
      if (c.severity != 'required') b.writeln('severity = ${_q(c.severity)}');
      if (c.timeoutSec > 0) b.writeln('timeout_sec = ${c.timeoutSec}');
      if (c.retries > 0) b.writeln('retries = ${c.retries}');
      if (c.needs.isNotEmpty) {
        b.writeln('needs = [${c.needs.map(_q).join(', ')}]');
      }
      if (c.repair.isNotEmpty) b.writeln('repair = ${_q(c.repair)}');
      if (c.repairAs.isNotEmpty) {
        b.writeln('repair_as = ${_q(c.repairAs)}');
      }
      if (c.repairLevel.isNotEmpty) {
        b.writeln('repair_level = ${_q(c.repairLevel)}');
      }
      if (c.repairRisk.isNotEmpty) {
        b.writeln('repair_risk = ${_q(c.repairRisk)}');
      }
    }
    b
      ..writeln()
      ..writeln('[finalize]')
      ..writeln('shutdown = $shutdown');
    if (snapshot.isNotEmpty) b.writeln('snapshot = ${_q(snapshot)}');
    if (scrub) b.writeln('scrub = true');
    return b.toString();
  }
}

/// A host file staged into the guest during provisioning
/// (`[[provision.files]]`). Empty [mode]/[owner] defer to engine
/// defaults.
