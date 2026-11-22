import 'automation_event.dart';
import 'dev_purposes.dart';

/// Per-step status of an automation run.
enum AutomationStepStatus { pending, running, done, failed }

class AutomationStep {
  AutomationStep({required this.id, required this.index});

  final String id;
  final int index;
  AutomationStepStatus status = AutomationStepStatus.pending;
  String message = '';
  String error = '';
}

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

enum AutomationRunStatus { idle, running, completed, failed, cancelled }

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

/// Purpose ids whose required checks assert ISOLATION — when one
/// fails the VM isn't broken, it's unsafe for its purpose
/// (AUT-VER-005).
const isolationPurposes = {'malware-lab', 'isolated-browser', 'private-comms'};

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

/// One entry of the `artifacts` manifest (AUT-EVI-004) — typed,
/// sized and hashed evidence produced by the run.
class ArtifactEntry {
  const ArtifactEntry({
    required this.path,
    required this.type,
    required this.size,
    this.sha256 = '',
  });

  final String path;
  final String type;
  final int size;
  final String sha256;

  static ArtifactEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final path = '${raw['path'] ?? ''}';
    if (path.isEmpty) return null;
    return ArtifactEntry(
      path: path,
      type: '${raw['type'] ?? 'unknown'}',
      size: raw['size'] is num ? (raw['size'] as num).toInt() : 0,
      sha256: '${raw['sha256'] ?? ''}',
    );
  }
}

/// One `provision.skip` record — a declared provision item the guest
/// dialect could not apply (mirrors the `provision-results.json`
/// `skips` rows the engine exports).
class ProvisionSkip {
  ProvisionSkip({
    required this.section,
    this.item = '',
    this.detail = '',
    this.reason = '',
    this.dialect = '',
    this.items = 0,
  });

  /// packages|sysctl|files|commands|env|identity|locale.
  final String section;
  final String item;

  /// The ignored facet — mode/owner/as/env — when the section itself
  /// applied but this detail did not.
  final String detail;
  final String reason;
  final String dialect;
  final int items;
}

/// One provision transfer/command outcome folded from
/// `provision.file`/`provision.command` events (AUT-FILE-005,
/// AUT-CMD-004) — keyed by destination/name so started→completed
/// updates the same row.
class ProvisionOp {
  ProvisionOp({required this.kind, required this.key, this.detail = ''});

  /// `file` or `command`.
  final String kind;
  final String key;
  String detail;
  String status = 'started'; // started|completed|failed
}

/// View-model a `quickprovision run` JSONL stream is folded into — pure and
/// synchronous so tests drive it with recorded event files.
class AutomationRun {
  AutomationRun();

  String runId = '';
  String vmName = '';
  String profileName = '';
  String osName = '';
  String release = '';
  String provider = '';
  String confPath = '';
  String vmDir = '';
  String artifactsDir = '';
  int sshPort = 0;
  List<AutomationStep> steps = [];
  List<VerifyResult> results = [];

  /// Engine's aggregate verify verdict (total/counts/failed/warned) —
  /// emitted once at the end of the verify phase.
  VerifySummary? verifySummary;
  AutomationRunStatus status = AutomationRunStatus.running;
  String error = '';
  String errorCode = '';
  double progress = 0;
  int fromStep = 0;
  bool resumed = false;
  bool reuse = false;

  /// Contract handshake (AUT-CON-001): null on legacy streams.
  int protocolVersion = 0;
  String producerVersion = '';

  /// AUT-DIA-003: last structured diagnostics payload, survives
  /// run.failed; replaced (not accumulated) if emitted twice.
  RunDiagnostics? diagnostics;

  /// AUT-EVI-004: artifact manifest — set by the `artifacts` event,
  /// refreshed by later manifests (seal emits the authoritative one).
  String artifactDirectory = '';
  bool artifactSealed = false;
  List<ArtifactEntry> artifacts = const [];

  /// AUT-ERR-002: structured failure metadata.
  String failurePhase = '';
  bool failureRecoverable = false;
  bool failureResumable = false;
  bool diagnosticsAvailable = false;

  /// AUT-TOML-001/AUT-LIF-004: sha256 of the profile file that produced
  /// this run, and its declared origin (gui|cli|batch|…). Empty on
  /// legacy streams.
  String profileHash = '';
  String origin = '';

  /// AUT-MID-002: "reconfigure" when the stream came from
  /// `quickprovision reconfigure` (provision+verify on an installed
  /// guest) — empty for normal pipeline runs. [targetRun] is the
  /// completed run whose sshPort/identity the reconfigure borrowed.
  String mode = '';
  String targetRun = '';

  /// Per-file/command provisioning outcomes, in emission order.
  final List<ProvisionOp> provisionOps = [];

  /// Declared provision items the guest dialect skipped — the honest
  /// gap between "profile asked" and "machine got".
  final List<ProvisionSkip> provisionSkips = [];

  /// AUT-ERR-003: engine `warning` events (VISUAL_FALLBACK,
  /// SOURCE_CHANGED, profile drift on resume, …) — bounded text,
  /// rendered as a warnings block so they never hide in the log.
  final List<String> warnings = [];

  /// AUT-EVI-007: latest artifact-relative screenshot path seen in
  /// `step.progress` — empty when the run produced none.
  String lastScreenshot = '';

  /// AUT-STA-004: ops-journal id from `plan.resolved` — feeds
  /// `status()` polling. Empty on legacy streams/pre-resolve.
  String opId = '';

  /// Profile's `automation.recheck_interval_min` — >0 asks the
  /// consumer to schedule periodic re-verification (degradation
  /// watch); the UI owns the timer, the engine just runs.
  int recheckIntervalMin = 0;

  /// AUT-STA-005: last journal verdict seen by the status poll —
  /// the recovery source when the event stream diverges.
  String journalState = '';

  /// AUT-STA-004: wall-clock of the last successful `status()` poll —
  /// rendered as "updated HH:MM:SS" so a silent poll loop is visible.
  DateTime? lastStatusAt;

  bool get isTerminal =>
      status == AutomationRunStatus.completed ||
      status == AutomationRunStatus.failed ||
      status == AutomationRunStatus.cancelled;

  AutomationStep? get currentStep =>
      steps.where((s) => s.status == AutomationStepStatus.running).firstOrNull;

  int get passedChecks => results.where((r) => r.pass).length;

  /// A check "failed" when the engine marked it failed/timedOut, or
  /// a legacy !pass verdict without a structured status — blocked and
  /// notApplicable never count (they didn't run).
  static bool checkFailed(VerifyResult r) => switch (r.status) {
    'failed' || 'timedOut' => true,
    'blocked' || 'notApplicable' || 'needsManualReview' => false,
    _ => !r.pass || r.timedOut,
  };

  /// Purpose prefix of a check name — `<purpose>-<check>` per the
  /// engine's expansion. Purpose ids themselves contain dashes
  /// (web-server, malware-lab), so match the longest catalogue id
  /// that prefixes the name rather than the first dash.
  static String purposeOf(String checkName) {
    var best = '';
    for (final id in devPurposeIds) {
      if (checkName.startsWith('$id-') && id.length > best.length) {
        best = id;
      }
    }
    return best;
  }

  /// Readiness per purpose group — each group independently rolls up
  /// to the worst verdict its checks carry. Checks without a purpose
  /// prefix land under ''.
  Map<String, RunReadiness> get purposeReadiness {
    final groups = <String, List<VerifyResult>>{};
    for (final r in results) {
      // A declared capability overrides purpose-prefix grouping —
      // purposes set it implicitly, hand-written profiles name it.
      groups
          .putIfAbsent(
            r.capability.isNotEmpty ? r.capability : purposeOf(r.name),
            () => [],
          )
          .add(r);
    }
    return {for (final e in groups.entries) e.key: _rollup(e.value, e.key)};
  }

  /// Overall readiness — the worst verdict across all results. A
  /// failed required check inside an isolation purpose marks the VM
  /// unsafeForPurpose; elsewhere it's a plain failure.
  RunReadiness get readiness {
    if (results.isEmpty) return RunReadiness.pending;
    final groups = purposeReadiness;
    if (groups.values.contains(RunReadiness.unsafeForPurpose)) {
      return RunReadiness.unsafeForPurpose;
    }
    if (groups.values.contains(RunReadiness.failed)) {
      return RunReadiness.failed;
    }
    if (groups.values.contains(RunReadiness.readyWithWarnings)) {
      return RunReadiness.readyWithWarnings;
    }
    return RunReadiness.ready;
  }

  static RunReadiness _rollup(List<VerifyResult> checks, String purpose) {
    var warnings = false;
    for (final r in checks) {
      if (!checkFailed(r)) continue;
      if (r.severity == 'required') {
        return isolationPurposes.contains(purpose)
            ? RunReadiness.unsafeForPurpose
            : RunReadiness.failed;
      }
      warnings = true;
    }
    return warnings ? RunReadiness.readyWithWarnings : RunReadiness.ready;
  }

  /// Folds one event into the run state. Unknown events are ignored —
  /// the stream can grow new types without breaking older UIs.
  ///
  /// AUT-LIF-001: once a terminal status lands, lifecycle events stop
  /// mutating run state — a late step.completed can't resurrect a
  /// failed run. Diagnostics/artifacts still fold: the engine emits
  /// the partial manifest *after* run.failed.
  void apply(AutomationEvent e) {
    if (isTerminal &&
        e.type != AutomationEvent.runDiagnostics &&
        e.type != AutomationEvent.artifacts &&
        e.type != AutomationEvent.warning &&
        e.type != AutomationEvent.protocol) {
      return;
    }
    if (e.run.isNotEmpty) runId = e.run;
    if (e.vm.isNotEmpty) vmName = e.vm;
    final d = e.data;
    switch (e.type) {
      case AutomationEvent.runStarted:
        profileName = '${d['profile'] ?? ''}';
        profileHash = '${d['profileHash'] ?? profileHash}';
        origin = '${d['origin'] ?? origin}';
        osName = '${d['os'] ?? ''}';
        release = '${d['release'] ?? ''}';
        provider = '${d['provider'] ?? ''}';
        reuse = d['reuse'] == true;
        mode = '${d['mode'] ?? ''}';
        targetRun = '${d['targetRun'] ?? ''}';
        recheckIntervalMin = d['recheckIntervalMin'] is num
            ? (d['recheckIntervalMin'] as num).toInt()
            : 0;
        _initSteps(d['steps']);
      case AutomationEvent.runResumed:
        resumed = true;
        profileName = '${d['profile'] ?? profileName}';
        profileHash = '${d['profileHash'] ?? profileHash}';
        origin = '${d['origin'] ?? origin}';
        fromStep = d['fromStep'] is num ? (d['fromStep'] as num).toInt() : 0;
        _initSteps(d['steps']);
        for (var i = 0; i < fromStep && i < steps.length; i++) {
          steps[i].status = AutomationStepStatus.done;
        }
      case AutomationEvent.protocol:
        // AUT-CON-001: v1 is the only contract this build consumes;
        // newer majors surface as a warning rather than breaking.
        protocolVersion = d['version'] is num
            ? (d['version'] as num).toInt()
            : 0;
        producerVersion = '${d['producerVersion'] ?? ''}';
      case AutomationEvent.runDiagnostics:
        diagnostics = RunDiagnostics.fromJson(d);
        diagnosticsAvailable = true;
      case AutomationEvent.artifacts:
        artifactDirectory = '${d['directory'] ?? artifactDirectory}';
        artifactSealed = d['sealed'] == true;
        artifacts = [
          if (d['files'] is List)
            for (final f in d['files'] as List) ?ArtifactEntry.fromJson(f),
        ];
      case AutomationEvent.planResolved:
        confPath = '${d['conf'] ?? ''}';
        sshPort = d['sshPort'] is num ? (d['sshPort'] as num).toInt() : 0;
        // AUT-STA-004: the engine reports its ops-journal id and VM
        // dir at resolve time — enough for `status` polling without
        // waiting for run.completed. Empty on legacy streams.
        opId = '${d['opId'] ?? opId}';
        final vd = '${d['vmDir'] ?? ''}';
        if (vd.isNotEmpty) vmDir = vd;
      case AutomationEvent.runIdentity:
        // AUT-STA-004: identity can arrive after plan.resolved —
        // fresh quickget downloads only learn vmDir/opId in
        // acquire(), resumes restore them from state.json.
        opId = '${d['opId'] ?? opId}';
        final vd = '${d['vmDir'] ?? ''}';
        if (vd.isNotEmpty) vmDir = vd;
      case AutomationEvent.stepStarted:
        _markStep(d, AutomationStepStatus.running);
      case AutomationEvent.stepProgress:
        final s = _findStep(d);
        if (s != null) {
          // AUT-TST-006: a hostile/buggy producer can stream
          // megabyte-sized messages — the model keeps a bounded tail.
          var msg = '${d['message'] ?? ''}';
          if (msg.length > 4096) msg = '${msg.substring(0, 4096)}…';
          s.message = msg;
        }
        // AUT-EVI-007: the engine attaches an artifact-relative
        // screenshot path to progress records — keep the latest so
        // the UI can offer a direct open action.
        final shot = '${d['screenshot'] ?? ''}';
        if (shot.isNotEmpty) lastScreenshot = shot;
      case AutomationEvent.stepCompleted:
        _markStep(d, AutomationStepStatus.done);
        if (d['progress'] is num) {
          progress = (d['progress'] as num).toDouble();
        }
      case AutomationEvent.stepFailed:
        _markStep(d, AutomationStepStatus.failed);
        final s = _findStep(d);
        if (s != null) s.error = '${d['error'] ?? ''}';
      case AutomationEvent.provisionCommand:
        _foldProvisionOp('command', '${d['name'] ?? ''}', d);
      case AutomationEvent.provisionFile:
        _foldProvisionOp('file', '${d['destination'] ?? ''}', d);
      case AutomationEvent.provisionUser:
        _foldProvisionOp('user', '${d['name'] ?? ''}', d);
      case AutomationEvent.provisionSysctl:
        // One record per run (count only) — a fixed key folds
        // started→completed onto the same row.
        _foldProvisionOp('sysctl', 'sysctl', d);
      case AutomationEvent.provisionScrub:
        // Per-item records with done|partial — keyed like files.
        _foldProvisionOp('scrub', '${d['item'] ?? ''}', d);
      case AutomationEvent.provisionSkip:
        provisionSkips.add(
          ProvisionSkip(
            section: '${d['section'] ?? ''}',
            item: '${d['item'] ?? ''}',
            detail: '${d['detail'] ?? ''}',
            reason: '${d['reason'] ?? ''}',
            dialect: '${d['dialect'] ?? ''}',
            items: d['items'] is num ? (d['items'] as num).toInt() : 0,
          ),
        );
      case AutomationEvent.provisionDesktop:
        // Autologin/desktop outcome — keyed by user so re-runs fold
        // onto the same row; rc maps to completed/failed like legacy ops.
        _foldProvisionOp('desktop', '${d['user'] ?? d['dm'] ?? ''}', d);
      case AutomationEvent.warning:
        // Engine warnings carry {code?, message} — keep both so the
        // UI can badge the kind without parsing prose.
        final code = '${d['code'] ?? ''}';
        var msg = '${d['message'] ?? d['error'] ?? ''}';
        if (msg.isEmpty) msg = code;
        if (msg.length > 2048) msg = '${msg.substring(0, 2048)}…';
        warnings.add(code.isEmpty ? msg : '$code: $msg');
        if (warnings.length > 50) warnings.removeAt(0);
      case AutomationEvent.verifyResult:
        // post_repair_checks re-verifications emit a second result
        // for an existing name — the fresh verdict replaces the
        // stale failure row instead of duplicating it.
        results.removeWhere((r) => r.name == '${d['name'] ?? ''}');
        results.add(
          VerifyResult(
            name: '${d['name'] ?? ''}',
            pass: d['pass'] == true,
            rc: d['rc'] is num ? (d['rc'] as num).toInt() : -1,
            expected: '${d['expected'] ?? ''}',
            matched: d['matched'] != false,
            output: '${d['output'] ?? ''}',
            status: '${d['status'] ?? ''}',
            severity: '${d['severity'] ?? 'required'}',
            blockedBy: '${d['blockedBy'] ?? ''}',
            timedOut: d['timedOut'] == true,
            type: '${d['type'] ?? ''}',
            attempts: d['attempts'] is num ? (d['attempts'] as num).toInt() : 0,
            durationMs: d['durationMs'] is num
                ? (d['durationMs'] as num).toInt()
                : 0,
            index: d['index'] is num ? (d['index'] as num).toInt() : 0,
            total: d['total'] is num ? (d['total'] as num).toInt() : 0,
            repaired: d['repaired'] == true,
            repairPending: d['repairPending'] == true,
            repairLevel: '${d['repairLevel'] ?? ''}',
            rebootRequired: d['rebootRequired'] == true,
            postRepairOf: '${d['postRepairOf'] ?? ''}',
            capability: '${d['capability'] ?? ''}',
          ),
        );
      case AutomationEvent.verifySummary:
        verifySummary = VerifySummary(
          total: d['total'] is num ? (d['total'] as num).toInt() : 0,
          counts: {
            if (d['counts'] is Map)
              for (final e in (d['counts'] as Map).entries)
                '${e.key}': e.value is num ? (e.value as num).toInt() : 0,
          },
          failed: d['failed'] is num ? (d['failed'] as num).toInt() : 0,
          warned: d['warned'] is num ? (d['warned'] as num).toInt() : 0,
        );
      case AutomationEvent.runCompleted:
        status = AutomationRunStatus.completed;
        progress = 1;
        vmName = '${d['vm'] ?? vmName}';
        vmDir = '${d['dir'] ?? vmDir}';
        artifactsDir = '${d['artifacts'] ?? ''}';
      case AutomationEvent.runFailed:
        errorCode = '${d['code'] ?? ''}';
        // AUT-TST-006: bound hostile payloads — the error renders in
        // the UI and must not become a memory sink.
        var err = '${d['error'] ?? d['message'] ?? ''}';
        if (err.length > 8192) err = '${err.substring(0, 8192)}…';
        error = err;
        failurePhase = '${d['phase'] ?? ''}';
        failureRecoverable = d['recoverable'] == true;
        failureResumable = d['resumable'] == true;
        diagnosticsAvailable =
            diagnosticsAvailable || d['diagnosticsAvailable'] == true;
        status = errorCode == 'CANCELLED'
            ? AutomationRunStatus.cancelled
            : AutomationRunStatus.failed;
    }
  }

  /// Folds a provision.file/provision.command record into
  /// [provisionOps] — same key updates in place (started→completed).
  void _foldProvisionOp(String kind, String key, Map<String, dynamic> d) {
    if (key.isEmpty) return;
    ProvisionOp? op;
    for (final o in provisionOps) {
      if (o.kind == kind && o.key == key) {
        op = o;
        break;
      }
    }
    op ??= () {
      final o = ProvisionOp(kind: kind, key: key);
      provisionOps.add(o);
      return o;
    }();
    final st = '${d['status'] ?? ''}';
    if (st.isNotEmpty) {
      op.status = st;
    } else if (d.containsKey('rc')) {
      // Legacy single-shot provision.command record.
      op.status = d['rc'] == 0 ? 'completed' : 'failed';
    }
    final bits = <String>[
      if ('${d['as'] ?? ''}'.isNotEmpty) 'as ${d['as']}',
      if (d['bytes'] is num) '${d['bytes']} B',
      if (d['count'] is num) '${d['count']} keys',
      if (d['rc'] is num) 'rc=${d['rc']}',
      if (d['durationMs'] is num) '${d['durationMs']}ms',
    ];
    if (bits.isNotEmpty) op.detail = bits.join(' · ');
  }

  void _initSteps(Object? raw) {
    if (raw is! List) return;
    steps = [
      for (var i = 0; i < raw.length; i++)
        AutomationStep(id: '${raw[i]}', index: i + 1),
    ];
  }

  AutomationStep? _findStep(Map<String, dynamic> d) {
    final id = '${d['step'] ?? ''}';
    for (final s in steps) {
      if (s.id == id) return s;
    }
    return null;
  }

  void _markStep(Map<String, dynamic> d, AutomationStepStatus st) {
    final s = _findStep(d);
    if (s != null) s.status = st;
  }
}

/// AUT-TST-006/AUT-SEC-003: artifact paths arrive over JSONL — only
/// plain basenames may ever be joined under the artifact directory.
/// Rejects traversal (`..`), absolute paths and Windows separators.
bool isSafeArtifactName(String path) =>
    path.isNotEmpty &&
    !path.contains('..') &&
    !path.startsWith('/') &&
    !path.contains(r'\');
