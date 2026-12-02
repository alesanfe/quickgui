// Split out of automation_profile.dart — same domain, same API
// (re-exported by automation_profile.dart so importers don't change).

class ProvisionFile {
  const ProvisionFile({
    required this.source,
    required this.destination,
    this.mode = '',
    this.owner = '',
  });

  final String source;
  final String destination;
  final String mode;
  final String owner;
}

/// A named guest command (`[[provision.commands]]`) — runs over SSH
/// after packages/services/files; emits `provision.command` events.

class ProvisionCommand {
  const ProvisionCommand({
    required this.name,
    required this.run,
    this.asUser = '',
    this.reboot = false,
    this.platforms = const [],
  });

  final String name;
  final String run;

  /// Privilege drop — `root` for system changes, empty = SSH user.
  final String asUser;

  /// Reboot the guest after this command succeeds and re-dial SSH
  /// before the next one — kernel/init changes need it.
  final bool reboot;

  /// Guest-family gate — same vocabulary as [[verify]] platforms
  /// (`linux`, `macos`, `windows`, `routeros`, `freebsd`, `openbsd`,
  /// `netbsd`, `dragonflybsd`, `illumos`, `haiku`). Empty runs on
  /// every guest; a mismatch
  /// resolves to `notApplicable` and the command never executes —
  /// a bash one-liner can never reach a PowerShell/RouterOS shell
  /// by classification accident.
  final List<String> platforms;
}

/// An extra account created during provisioning (`[[provision.users]]`)
/// — idempotent (`id` probe before useradd); the sudoers.d entry and
/// authorized_keys are (re)applied on every run.

class ProvisionUser {
  const ProvisionUser({
    required this.name,
    this.shell = '',
    this.groups = const [],
    this.sudo = false,
    this.key = '',
  });

  final String name;
  final String shell;
  final List<String> groups;
  final bool sudo;

  /// One authorized_keys line (`ssh-ed25519 AAAA…` — the engine
  /// validates the strict key shape at load time).
  final String key;
}

/// A post-provision check — `run` executes over SSH in the guest and
/// passes when rc==0 and `expect` (when set) appears in the output.
/// [severity] decides whether a failure fails the run ("required",
/// the default) or is only reported ("warning", "info"). [needs]
/// names earlier checks that must pass first — a failed dependency
/// marks this one "blocked" instead of running it. [timeoutSec] and
/// [retries] bound and harden flaky checks.
