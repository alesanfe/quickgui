// dev_purposes.dart: the VM-purpose role catalogue mirrored from
// tools/quickprovision/purposes.go — the GUI offers the picker, the
// ENGINE expands each id into packages, install-if-absent toolchain
// commands, resource floors, env-var declarations and smoke checks.
// If the catalogue drifts, `quickprovision plan` rejects the TOML
// with `unknown purpose "x" (catalogue: …)` — the drift test feeds
// every id here through the real binary.
part 'dev_purposes_development.dart';
part 'dev_purposes_desktop.dart';
part 'dev_purposes_servers.dart';
part 'dev_purposes_selfhosted.dart';
part 'dev_purposes_gameservers.dart';
part 'dev_purposes_tail.dart';

class DevPurpose {
  const DevPurpose({
    required this.id,
    required this.desc,
    required this.category,
    this.minCpus = 0,
    this.minGiB = 0,
    this.needsEnv = const [],
  });
  final String id;

  /// What the role provisions — shown as the chip tooltip.
  final String desc;

  /// UI grouping under the role-picker section.
  final PurposeCategory category;

  /// Resource floors the engine raises to when the declared machine
  /// is under them — the form mirrors them so the previewed TOML
  /// already shows the effective values.
  final int minCpus;
  final int minGiB;

  /// Env vars the role's provision commands consume — the engine
  /// splices them into `provision.env`; values resolve from the
  /// keyring at run time (Settings → API keys), never from TOML.
  final List<String> needsEnv;
}

enum PurposeCategory { development, desktop, servers, security, testing, ai }

/// Catalogue ids — the run model matches `verify` check prefixes
/// (`<purpose>-<check>`) against these to group readiness.
final Set<String> devPurposeIds = {for (final p in devPurposes) p.id};

/// Display order + labels for the grouped picker.
const purposeCategories = <PurposeCategory, String>{
  PurposeCategory.development: 'Development',
  PurposeCategory.desktop: 'Desktop & office',
  PurposeCategory.servers: 'Servers',
  PurposeCategory.security: 'Security & labs',
  PurposeCategory.testing: 'Testing & rescue',
  PurposeCategory.ai: 'AI & data',
};

/// Engine catalogue (purposes.go) — keep ids in sync.
const devPurposes = <DevPurpose>[
  ..._devPurposesDevelopment,
  ..._devPurposesDesktop,
  ..._devPurposesServers,
  ..._devPurposesSelfHosted,
  ..._devPurposesGameServers,
  ..._devPurposesTail,
];
