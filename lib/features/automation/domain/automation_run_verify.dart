part of 'automation_run.dart';

/// Result of a single [[verify]] check.
class VerifyResult {
  const VerifyResult({
    required this.name,
    required this.pass,
    required this.rc,
    required this.output,
    this.expected = '',
    this.matched = true,
    this.status = '',
    this.severity = 'required',
    this.blockedBy = '',
    this.timedOut = false,
    this.type = '',
    this.attempts = 0,
    this.durationMs = 0,
    this.index = 0,
    this.total = 0,
    this.repaired = false,
    this.repairPending = false,
    this.repairLevel = '',
    this.rebootRequired = false,
    this.postRepairOf = '',
    this.capability = '',
  });

  final String name;
  final bool pass;
  final int rc;
  final String output;

  /// AUT-VER-003: the `expect` substring the engine matched against —
  /// empty when the check has no expectation. [matched] separates
  /// "command failed" from "output didn't contain expected".
  final String expected;
  final bool matched;

  /// Structured state the engine reports: passed, failed, timedOut,
  /// blocked (dependency failed — never ran). Empty on older engines —
  /// falls back to [pass] for rendering.
  final String status;
  final String severity;
  final String blockedBy;
  final bool timedOut;

  /// Engine check kind (command, service, tcp, qmp, …) — tcp/qmp/proc
  /// run on the HOST without SSH, so the UI badges them differently.
  final String type;

  /// How many tries the engine made (1 + retries) and how long the
  /// last one took — explains a slow/flaky check without log digging.
  final int attempts;
  final int durationMs;

  /// Position inside the check list (index of total) — progress
  /// within the verify phase, straight from the event.
  final int index;
  final int total;

  /// A failed check whose `repair` command ran and passed on
  /// re-check — evidence the fix worked, not just that it ran.
  final bool repaired;

  /// Repair-policy verdicts: [repairPending] means a declared fix
  /// exists but its [repairLevel] wasn't approved (or is manual-only)
  /// — the action was reported, not run. [rebootRequired] flags a
  /// repair whose fix needs a fresh boot to prove out.
  final bool repairPending;
  final String repairLevel;
  final bool rebootRequired;

  /// Names the check whose repair triggered this re-verification —
  /// the engine emits a second result for the same name when a
  /// `post_repair_checks` probe gets a fresh verdict.
  final String postRepairOf;

  /// Capability the check declared — overrides purpose-prefix
  /// grouping in the readiness rollup (hand-written profiles can
  /// name their own capabilities).
  final String capability;
}

/// Aggregate verdict from `verify.summary` — per-status counts plus
/// the failed/warned lists the engine computed.
class VerifySummary {
  const VerifySummary({
    this.total = 0,
    this.counts = const {},
    this.failed = 0,
    this.warned = 0,
  });

  final int total;
  final Map<String, int> counts;
  final int failed;
  final int warned;

  int get passed => counts['passed'] ?? 0;
}

/// "Is the VM fit for its declared purpose" — derived from verify
/// results, not from whether the pipeline finished. A required
/// failure on an isolation-critical purpose is UNSAFE (the lab
/// can't be trusted), not merely failed; non-required failures
/// leave the VM usable-with-warnings.
enum RunReadiness {
  pending,
  ready,
  readyWithWarnings,
  unsafeForPurpose,
  failed,
}

/// Structured failure diagnostics from `run.diagnostics` (AUT-DIA-003)
/// — serial/seed tails with truncation flags, screenshots and any
/// collection errors, kept after run.failed so the UI can render
/// sections instead of parsing the prose blob in `error`.
class RunDiagnostics {
  const RunDiagnostics({
    this.reason = '',
    this.phase = '',
    this.serialTail = '',
    this.serialTruncated = false,
    this.seedTail = '',
    this.seedTruncated = false,
    this.screenshots = const [],
    this.errors = const [],
  });

  final String reason;
  final String phase;
  final String serialTail;
  final bool serialTruncated;
  final String seedTail;
  final bool seedTruncated;
  final List<String> screenshots;
  final List<String> errors;

  factory RunDiagnostics.fromJson(Map<String, dynamic> d) {
    String tailOf(Object? section) =>
        section is Map ? '${section['tail'] ?? ''}' : '';
    bool truncOf(Object? section) =>
        section is Map && section['truncated'] == true;
    return RunDiagnostics(
      reason: '${d['reason'] ?? ''}',
      phase: '${d['phase'] ?? ''}',
      serialTail: tailOf(d['serial']),
      serialTruncated: truncOf(d['serial']),
      seedTail: tailOf(d['seed']),
      seedTruncated: truncOf(d['seed']),
      screenshots: [
        if (d['screenshots'] is List)
          for (final s in d['screenshots'] as List)
            if (s is Map) '${s['path'] ?? ''}',
      ],
      errors: [
        if (d['errors'] is List)
          for (final e in d['errors'] as List) '$e',
      ],
    );
  }
}
