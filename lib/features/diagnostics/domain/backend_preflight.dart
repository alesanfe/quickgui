/// Structured backend preflight: the set of host prerequisites quickgui
/// needs before quickemu/quickget can actually do work, each with an
/// actionable remediation. Portable artifacts (AppImage, .zip, .dmg)
/// have no package manager to resolve these, so the app must detect and
/// explain them itself — see docs/release/artifact-support-matrix.md.
library;

/// Outcome of a single prerequisite check.
enum PreflightStatus {
  /// Present and usable.
  ok,

  /// Required but absent — blocks VM operations.
  missing,

  /// Present but degraded (e.g. found on disk but not on PATH).
  degraded,

  /// Could not be determined — treated as non-blocking.
  unknown,
}

/// How much a missing item matters.
enum PreflightSeverity {
  /// Without it the core feature cannot work at all.
  required,

  /// Needed for a subset of features (e.g. TPM for Windows guests).
  recommended,

  /// Nice-to-have accelerator or convenience.
  optional,
}

/// One concrete remediation action — a copyable command, a doc link or a
/// plain instruction. Exactly one of [command]/[url]/[note] is set.
class RemediationStep {
  const RemediationStep.command(this.label, this.command)
    : url = null,
      note = null;
  const RemediationStep.url(this.label, this.url) : command = null, note = null;
  const RemediationStep.note(this.label, this.note)
    : command = null,
      url = null;

  /// Short action title shown to the user.
  final String label;

  /// Copyable shell command (e.g. `sudo apt install quickemu`).
  final String? command;

  /// Documentation/install URL.
  final String? url;

  /// Free-text instruction when no command applies.
  final String? note;
}

/// A single prerequisite check result.
class PreflightItem {
  const PreflightItem({
    required this.id,
    required this.title,
    required this.status,
    required this.severity,
    this.detail,
    this.foundAt,
    this.remediation = const [],
  });

  /// Stable machine id, e.g. `quickemu`, `kvm`, `gtk3`.
  final String id;

  /// Human-readable name.
  final String title;

  final PreflightStatus status;
  final PreflightSeverity severity;

  /// Extra context, e.g. resolved version or "found at /opt/homebrew/bin".
  final String? detail;

  /// Absolute path where the tool was found outside PATH, when relevant.
  final String? foundAt;

  /// Ordered fix actions, most likely first.
  final List<RemediationStep> remediation;

  bool get isOk => status == PreflightStatus.ok;
  bool get blocks =>
      severity == PreflightSeverity.required &&
      (status == PreflightStatus.missing || status == PreflightStatus.degraded);
}

/// The full preflight result for the current host.
class BackendPreflight {
  const BackendPreflight(this.items);

  final List<PreflightItem> items;

  PreflightItem? byId(String id) {
    for (final i in items) {
      if (i.id == id) return i;
    }
    return null;
  }

  /// Items that prevent core VM operations.
  List<PreflightItem> get blockers =>
      items.where((i) => i.blocks).toList(growable: false);

  /// Non-blocking gaps worth surfacing (recommended/optional missing).
  List<PreflightItem> get warnings => items
      .where(
        (i) =>
            !i.blocks &&
            (i.status == PreflightStatus.missing ||
                i.status == PreflightStatus.degraded),
      )
      .toList(growable: false);

  /// True when nothing required is missing/degraded.
  bool get isReady => blockers.isEmpty;
}
