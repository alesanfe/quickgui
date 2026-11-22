import 'package:meta/meta.dart';
import 'package:quickgui/features/automation/domain/profile_validation.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';

/// Contract between quickgui and the automation engine (`quickprovision`).
///
/// The engine is a sibling binary of quickemu/quickget: profiles go in
/// as TOML files, runs come out as a JSONL event stream on stdout and
/// journal entries in the VM's ops store. Presentation only ever sees
/// this interface — the concrete adapter lives in infrastructure.
abstract class AutomationBackend {
  /// True when the `quickprovision` binary is available on this host.
  Future<bool> checkAvailability();

  /// `quickprovision plan --profile <path>` — resolves the profile against
  /// the catalogue and returns the envelope `data` payload (steps,
  /// provider, resources, warnings). [environment] supplies `password_env`
  /// resolution so the plan preflight doesn't flag a false lockout.
  /// AUT-TOML-003: failures carry the engine's error envelope — the UI
  /// shows line/column context instead of a bare "could not resolve".
  Future<AutomationPlanResult> plan(
    String profilePath, {
    Map<String, String>? environment,
  });

  /// `quickprovision validate --profile <path>` — coded pre-flight:
  /// `{valid, issues:[{code,severity,field,message,parameters}]}` in
  /// the v1 envelope. Null when the engine predates the subcommand or
  /// the call fails — callers fall back to plan's BAD_PROFILE surface.
  Future<AutomationValidationResult?> validate(String profilePath);

  /// Starts `quickprovision run --profile <path> --dir <workDir>`. The
  /// caller owns the process: stdout carries the JSONL event stream,
  /// exitCode reports completion and kill() is the last-resort stop
  /// (journal cancel via [cancel] is the clean path).
  Future<RunningProc> startRun(
    String profilePath,
    String workDir, {
    Map<String, String>? environment,
  });

  /// `quickprovision run --profile PATH --dir WORKDIR --attach
  /// TARGET` — provisions/verifies an already-installed VM: no
  /// install, no image acquisition, no seal, and the guest is never
  /// powered off. [attachTarget] is a VM name, directory or .conf
  /// path resolved under [workDir] by the engine.
  Future<RunningProc> startAttachRun(
    String profilePath,
    String workDir,
    String attachTarget, {
    Map<String, String>? environment,
  });

  /// `quickprovision resume --vmdir <vmDir>` — re-enters the newest
  /// unfinished run under the VM's `.quickprovision/` at the first step
  /// that never completed, continuing the same event stream.
  Future<RunningProc> resumeRun(
    String vmDir, {
    Map<String, String>? environment,
  });

  /// `quickprovision reconfigure --profile <path> --vmdir <vmDir>`
  /// (AUT-MID-002/003) — re-applies the profile's provisioning
  /// (packages/services/files/commands + verify checks) to an
  /// already-installed guest over SSH. Only completed runs qualify;
  /// [runId] pins a specific one when several exist. The stream is
  /// the same JSONL contract as `run` — steps are provision+verify.
  Future<RunningProc> reconfigureRun(
    String profilePath,
    String vmDir, {
    Map<String, String>? environment,
    String runId = '',
  });

  /// `quickprovision cancel --vmdir <vmDir> --id <op>` — flags the journal
  /// entry; the runner aborts at the next step boundary and cleans up
  /// its own QEMU.
  Future<ProcResult> cancel(String vmDir, String operationId);

  /// `quickprovision status --vmdir <vmDir> --id <op>` — reads the ops
  /// journal entry for a run (AUT-STA-001). Works for runs launched
  /// from the GUI and external/batch runs alike; null when the entry
  /// cannot be read or parsed.
  Future<AutomationOpStatus?> status(String vmDir, String operationId);

  /// `quickprovision list --vmdir <vmDir>` — discovers provision runs
  /// under `<vmDir>/.quickprovision/*/state.json` (AUT-RUN-001/002).
  /// Read-only and tolerant: corrupt state files are skipped, so the
  /// result is always whatever evidence exists. Empty list on error.
  Future<List<AutomationRunSummary>> listRuns(String vmDir);

  /// `quickprovision verify-artifacts --dir <artDir>` — re-hashes every
  /// file listed in SHA256SUMS and reports per-file status
  /// (AUT-EVI-003). Read-only; null when the manifest is missing or
  /// the engine is too old to know the subcommand.
  Future<AutomationIntegrityResult?> verifyArtifacts(String artifactsDir);
}

/// Result of `quickprovision validate` — the engine's coded verdict.
/// [issues] carries stable codes (EXPECT_NOT_ALLOWED_FOR_SILENT_CHECK,
/// UNKNOWN_PLATFORM, …) the UI localizes; PROFILE_INVALID wraps the
/// fail-fast semantic errors validateProfile reports as prose.
class AutomationValidationResult {
  const AutomationValidationResult({
    required this.valid,
    this.issues = const [],
  });

  final bool valid;
  final List<ProfileIssue> issues;
}

/// Result of `quickprovision plan` — either the resolved plan or the
/// engine's structured error (syntax/schema/semantic).
class AutomationPlanResult {
  const AutomationPlanResult({this.plan, this.error});

  final ProvisionPlan? plan;
  final String? error;

  bool get ok => plan != null;
}

/// Verdict of `quickprovision verify-artifacts` — per-file integrity
/// against the sealed SHA256SUMS manifest.
class AutomationIntegrityResult {
  const AutomationIntegrityResult({
    required this.checked,
    required this.ok,
    required this.bad,
    this.results = const {},
  });

  final int checked;
  final int ok;
  final int bad;

  /// `path → status` where status is ok|missing|mismatch|invalid-path.
  final Map<String, String> results;

  bool get isValid => bad == 0 && checked > 0;

  static AutomationIntegrityResult? fromJson(Object? decoded) {
    if (decoded is! Map) return null;
    // v1 error envelopes ({"error": {...}}) and foreign payloads are
    // not verdicts — the caller shows "unavailable", not "failed".
    if (decoded.containsKey('error')) return null;
    final raw = decoded['results'];
    if (raw is! List) return null;
    final results = <String, String>{};
    for (final r in raw) {
      if (r is Map) {
        results['${r['path'] ?? ''}'] = '${r['status'] ?? 'unknown'}';
      }
    }
    return AutomationIntegrityResult(
      checked: decoded['checked'] is num
          ? (decoded['checked'] as num).toInt()
          : results.length,
      ok: decoded['ok'] is num ? (decoded['ok'] as num).toInt() : 0,
      bad: decoded['bad'] is num ? (decoded['bad'] as num).toInt() : 0,
      results: results,
    );
  }
}

/// Ops-journal view of a run (`quickemu-ops status` payload) — the
/// engine's own authority on whether a run is alive, finished or
/// cancel-requested, independent of any live stdout stream.
class AutomationOpStatus {
  const AutomationOpStatus({
    required this.id,
    required this.state,
    this.progress = 0,
    this.type = '',
    this.vm = '',
    this.message = '',
    this.code = '',
  });

  final String id;
  final String state;
  final int progress;
  final String type;
  final String vm;
  final String message;
  final String code;

  bool get isTerminal =>
      state == 'completed' || state == 'failed' || state == 'cancelled';

  static AutomationOpStatus? fromJson(Object? decoded) {
    if (decoded is! Map) return null;
    final id = '${decoded['id'] ?? decoded['operationId'] ?? ''}';
    final state = '${decoded['state'] ?? ''}';
    if (id.isEmpty || state.isEmpty) return null;
    return AutomationOpStatus(
      id: id,
      state: state,
      progress: decoded['progress'] is num
          ? (decoded['progress'] as num).toInt()
          : 0,
      type: '${decoded['type'] ?? ''}',
      vm: '${decoded['vm'] ?? ''}',
      message: '${decoded['message'] ?? ''}',
      code: '${decoded['code'] ?? ''}',
    );
  }
}

/// One discovered run from `quickprovision list` — enough to decide
/// whether to inspect, resume or cancel without launching anything.
@immutable
class AutomationRunSummary {
  const AutomationRunSummary({
    required this.runId,
    required this.vmDir,
    required this.status,
    this.profile = '',
    this.workdir = '',
    this.artifactsDir = '',
    this.opId = '',
    this.origin = '',
    this.profileHash = '',
    this.journalState = '',
    this.sshPort = 0,
    this.completedIndex = 0,
    this.currentStep = '',
    this.lastError = '',
    this.resumable = false,
    this.external = true,
    this.createdAt = '',
    this.updatedAt = '',
    this.provider = '',
  });

  final String runId;
  final String vmDir;
  final String status;
  final String profile;
  final String workdir;
  final String artifactsDir;

  /// Ops-journal id — feeds `status()`/`cancel()` for this run when
  /// the state file recorded one (newer engines only).
  final String opId;

  /// AUT-LIF-004: declared origin (gui|cli|batch|…) and the sha256 of
  /// the profile that produced the run (AUT-TOML-001).
  final String origin;
  final String profileHash;

  /// AUT-RUN-005: latest ops-journal verdict for this run, filled by
  /// `AutomationController.discoverRuns` — distinguishes a dead
  /// "running" state (interrupted/resumable) from a live one.
  final String journalState;
  final int sshPort;
  final int completedIndex;

  /// AUT-STA-003: in-flight step id and the error that failed the
  /// run — straight from state.json, empty on older engines.
  final String currentStep;
  final String lastError;
  final bool resumable;

  /// True for runs discovered on disk (CLI/batch origins) rather than
  /// launched through this GUI session.
  final bool external;

  /// AUT-RUN-003: RFC3339 lifecycle timestamps from the engine's
  /// `list` payload — empty on pre-timestamp engines. createdAt
  /// survives resume; updatedAt tracks the last state save.
  final String createdAt;
  final String updatedAt;

  /// Provider id persisted in state.json — "attach" marks a
  /// `run --attach` provisioning of an already-installed VM.
  final String provider;

  bool get isTerminal => status == 'completed';

  /// AUT-MODEL-001: field-preserving copy — every enrichment/merge
  /// site MUST go through this so a partial update can't silently
  /// drop fields (workdir/provider were lost this way before).
  AutomationRunSummary copyWith({
    String? runId,
    String? vmDir,
    String? status,
    String? profile,
    String? workdir,
    String? artifactsDir,
    String? opId,
    String? origin,
    String? profileHash,
    String? journalState,
    int? sshPort,
    int? completedIndex,
    String? currentStep,
    String? lastError,
    bool? resumable,
    bool? external,
    String? createdAt,
    String? updatedAt,
    String? provider,
  }) => AutomationRunSummary(
    runId: runId ?? this.runId,
    vmDir: vmDir ?? this.vmDir,
    status: status ?? this.status,
    profile: profile ?? this.profile,
    workdir: workdir ?? this.workdir,
    artifactsDir: artifactsDir ?? this.artifactsDir,
    opId: opId ?? this.opId,
    origin: origin ?? this.origin,
    profileHash: profileHash ?? this.profileHash,
    journalState: journalState ?? this.journalState,
    sshPort: sshPort ?? this.sshPort,
    completedIndex: completedIndex ?? this.completedIndex,
    currentStep: currentStep ?? this.currentStep,
    lastError: lastError ?? this.lastError,
    resumable: resumable ?? this.resumable,
    external: external ?? this.external,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    provider: provider ?? this.provider,
  );

  @override
  bool operator ==(Object other) =>
      other is AutomationRunSummary &&
      other.runId == runId &&
      other.vmDir == vmDir &&
      other.status == status &&
      other.profile == profile &&
      other.workdir == workdir &&
      other.artifactsDir == artifactsDir &&
      other.opId == opId &&
      other.origin == origin &&
      other.profileHash == profileHash &&
      other.journalState == journalState &&
      other.sshPort == sshPort &&
      other.completedIndex == completedIndex &&
      other.currentStep == currentStep &&
      other.lastError == lastError &&
      other.resumable == resumable &&
      other.external == external &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt &&
      other.provider == provider;

  @override
  int get hashCode => Object.hashAll([
    runId,
    vmDir,
    status,
    profile,
    workdir,
    artifactsDir,
    opId,
    origin,
    profileHash,
    journalState,
    sshPort,
    completedIndex,
    currentStep,
    lastError,
    resumable,
    external,
    createdAt,
    updatedAt,
    provider,
  ]);

  static AutomationRunSummary? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final runId = '${raw['runId'] ?? ''}';
    if (runId.isEmpty) return null;
    return AutomationRunSummary(
      runId: runId,
      vmDir: '${raw['vmDir'] ?? ''}',
      status: '${raw['status'] ?? 'unknown'}',
      profile: '${raw['profile'] ?? ''}',
      workdir: '${raw['workdir'] ?? ''}',
      artifactsDir: '${raw['artifactsDir'] ?? ''}',
      opId: '${raw['opId'] ?? ''}',
      origin: '${raw['origin'] ?? ''}',
      profileHash: '${raw['profileHash'] ?? ''}',
      journalState: '${raw['journalState'] ?? ''}',
      sshPort: raw['sshPort'] is num ? (raw['sshPort'] as num).toInt() : 0,
      completedIndex: raw['completedIndex'] is num
          ? (raw['completedIndex'] as num).toInt()
          : 0,
      currentStep: '${raw['currentStep'] ?? ''}',
      lastError: '${raw['lastError'] ?? ''}',
      resumable: raw['resumable'] == true,
      external: raw['external'] != false,
      createdAt: '${raw['createdAt'] ?? ''}',
      updatedAt: '${raw['updatedAt'] ?? ''}',
      provider: '${raw['provider'] ?? ''}',
    );
  }
}
