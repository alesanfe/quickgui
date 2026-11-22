import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:path/path.dart' as p;

import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/automation/application/ports/automation_backend.dart';
import 'package:quickgui/features/automation/domain/automation_event.dart';
import 'package:quickgui/features/automation/domain/automation_profile.dart';
import 'package:quickgui/features/automation/domain/profile_validation.dart';
import 'package:quickgui/features/automation/domain/automation_run.dart';
import 'package:quickgui/features/automation/infrastructure/quickprovision_backend.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';
import 'package:quickgui/infrastructure/process/system_process_runner.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';
import 'package:quickgui/shared/models/operation_state.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';

/// The automation engine backend (`quickprovision` CLI adapter).
final automationBackendProvider = Provider<AutomationBackend>(
  (ref) => QuickprovisionBackend(
    SystemProcessRunner(),
    workingDirectory: () => ref.read(workingDirectoryProvider),
  ),
);

/// `quickprovision` availability on PATH — null while probing.
final automationAvailableProvider = FutureProvider<bool>(
  (ref) => ref.watch(automationBackendProvider).checkAvailability(),
);

/// GUEST-06: the session keyring backing store — overridable in tests.
final automationSecretsProvider = Provider<SecretStore>((ref) => SecretStore());

/// UI-facing state of the automation feature: the last plan preview
/// plus the live/finished run the event stream produced.
class AutomationUiState {
  const AutomationUiState({
    this.plan,
    this.profilePath,
    this.run,
    this.log = const [],
    this.busy = false,
    this.rawToml,
    this.rawTomlModified = false,
    this.externalRuns = const [],
    this.hiddenRunKeys = const {},
    this.planError,
    this.logDropped = 0,
    this.discoveryFailures = 0,
  });

  /// Envelope `data` from `quickprovision plan` — steps/provider/warnings.
  final ProvisionPlan? plan;

  /// Where the generated TOML profile was written.
  final String? profilePath;

  /// Folded event-stream state — null until the first run.
  final AutomationRun? run;

  /// Described event lines, newest last (bounded tail).
  final List<String> log;

  /// A blocking request (plan/write) is in flight.
  final bool busy;

  /// AUT-TOML-002: when set, this TOML — not `profile.toToml()` — is
  /// the source of truth for the next plan/run. The form keeps its
  /// values for display but never silently overwrites the edit.
  final String? rawToml;

  /// True once the user edited the raw TOML by hand.
  final bool rawTomlModified;

  /// AUT-RUN-004: runs discovered on disk under the work dir's VM
  /// folders (external/CLI/batch origins), newest first.
  final List<AutomationRunSummary> externalRuns;

  /// AUT-RUN-004: `vmDir|runId` keys the user hid from the found-runs
  /// list — persisted in preferences, never deletes evidence.
  final Set<String> hiddenRunKeys;

  /// AUT-TOML-003: engine-reported plan failure (syntax/schema with
  /// line/column context) — distinct from a missing binary.
  final String? planError;

  /// AUT-UX-004: how many log lines the bounded tail discarded —
  /// the full stream lives in the run's events.jsonl artifact.
  final int logDropped;

  /// AUT-DISC-007: VM dirs the last discovery scan could not inspect
  /// (deleted, permission denied, engine error). >0 means the run
  /// list may be incomplete — surfaced as a note, never silent.
  final int discoveryFailures;

  AutomationUiState copyWith({
    ProvisionPlan? Function()? plan,
    String? profilePath,
    AutomationRun? run,
    List<String>? log,
    bool? busy,
    String? Function()? rawToml,
    bool? rawTomlModified,
    List<AutomationRunSummary>? externalRuns,
    Set<String>? hiddenRunKeys,
    String? Function()? planError,
    int? logDropped,
    int? discoveryFailures,
  }) => AutomationUiState(
    plan: plan != null ? plan() : this.plan,
    profilePath: profilePath ?? this.profilePath,
    run: run ?? this.run,
    log: log ?? this.log,
    busy: busy ?? this.busy,
    rawToml: rawToml != null ? rawToml() : this.rawToml,
    rawTomlModified: rawTomlModified ?? this.rawTomlModified,
    externalRuns: externalRuns ?? this.externalRuns,
    hiddenRunKeys: hiddenRunKeys ?? this.hiddenRunKeys,
    planError: planError != null ? planError() : this.planError,
    logDropped: logDropped ?? this.logDropped,
    discoveryFailures: discoveryFailures ?? this.discoveryFailures,
  );
}

/// Drives quickprovision runs: profile → TOML file → process → folded
/// [AutomationRun], mirrored into the activity centre as one
/// [OperationKind.automation] operation.
class AutomationController extends Notifier<AutomationUiState> {
  static const _logLimit = 200;

  RunningProc? _proc;
  AppOperation? _op;
  String? _runSlug;
  StreamSubscription<String>? _stdoutSub;
  StreamSubscription<String>? _stderrSub;
  Timer? _statusTimer;
  Timer? _recheckTimer;
  int _statusMisses = 0;
  int _journalTerminalSeen = 0;
  String _lastWorkDir = '';

  /// AUT-STA-004: the page suspends journal polling while the app is
  /// hidden/minimized — the 3 s timer keeps ticking but skips the
  /// status() call; manual refresh still works.
  bool _pollingPaused = false;

  @override
  AutomationUiState build() {
    ref.onDispose(() {
      unawaited(_stdoutSub?.cancel());
      unawaited(_stderrSub?.cancel());
      _statusTimer?.cancel();
      _recheckTimer?.cancel();
    });
    return const AutomationUiState();
  }

  /// Writes [profile] as TOML under `<workDir>/automation-profiles/`
  /// and returns the file path (also stored in state). When the user
  /// edited the raw TOML (AUT-TOML-002) that text wins over the
  /// form-generated document — the form never silently overwrites it.
  Future<String> writeProfile(AutomationProfile profile, String workDir) async {
    final run = state.run;
    if (run != null && !run.isTerminal) {
      throw StateError('a run is in flight — profiles are immutable');
    }
    final dir = Directory(p.join(workDir, 'automation-profiles'));
    await dir.create(recursive: true);
    final path = p.join(dir.path, '${profile.slug}.toml');
    final raw = state.rawToml;
    await File(path).writeAsString(
      raw != null && state.rawTomlModified ? raw : profile.toToml(),
    );
    // ONB-02: credentials reference the keyring (password_env), but
    // profiles still carry user identity — keep them owner-only.
    await runHost('chmod', ['600', path]);
    state = state.copyWith(profilePath: path);
    return path;
  }

  /// `quickprovision plan` preview — resolves steps/provider/warnings
  /// without starting anything.
  Future<ProvisionPlan?> previewPlan(
    AutomationProfile profile,
    String workDir,
  ) async {
    state = state.copyWith(busy: true);
    try {
      final path = await writeProfile(profile, workDir);
      // Coded pre-flight — the engine's `validate` reports issue codes
      // the form mirror can't see (raw-TOML edits, preset expansions,
      // provision-level rules). Older engines lack the subcommand →
      // null → plan's own BAD_PROFILE surface stays the fallback.
      final verdict = await ref.read(automationBackendProvider).validate(path);
      if (verdict != null && !verdict.valid) {
        state = state.copyWith(
          plan: () => null,
          planError: () => verdict.issues.map(profileIssueText).join('\n'),
        );
        return null;
      }
      final res = await ref
          .read(automationBackendProvider)
          .plan(path, environment: await _secretEnv(profile, path));
      state = state.copyWith(plan: () => res.plan, planError: () => res.error);
      return res.plan;
    } finally {
      state = state.copyWith(busy: false);
    }
  }

  /// Starts a fresh run of [profile]. Events fold into the state's
  /// run; the activity centre op mirrors progress and cancellation.
  Future<void> start(AutomationProfile profile, String workDir) async {
    final path = await writeProfile(profile, workDir);
    final run = AutomationRun();
    state = AutomationUiState(plan: state.plan, profilePath: path, run: run);
    final backend = ref.read(automationBackendProvider);
    _op = ref
        .read(activityProvider.notifier)
        .start(
          OperationKind.automation,
          profile.name.isNotEmpty ? profile.name : profile.slug,
          onCancel: cancelRun,
        );
    // GUEST-06: persist the password to the keyring (never the TOML)
    // so a later resume can still resolve password_env; the env var
    // rides into the child process below.
    if (profile.password.isNotEmpty) {
      _runSlug = profile.slug;
      unawaited(
        ref
            .read(automationSecretsProvider)
            .store(profile.slug, profile.password),
      );
    }
    _proc = await backend.startRun(
      path,
      workDir,
      environment: await _secretEnv(profile, path),
    );
    _wire(_proc!, run, workDir);
  }

  /// `run --attach` against an already-installed VM — same secret
  /// handling as [start] (credentials come from identity.password /
  /// password_env / ssh_key_file, never the run key) but the engine
  /// binds to [attachTarget]'s conf instead of installing anything.
  Future<void> attach(
    AutomationProfile profile,
    String workDir,
    String attachTarget,
  ) async {
    final path = await writeProfile(profile, workDir);
    final run = AutomationRun();
    state = AutomationUiState(plan: state.plan, profilePath: path, run: run);
    final backend = ref.read(automationBackendProvider);
    _op = ref
        .read(activityProvider.notifier)
        .start(
          OperationKind.automation,
          '${profile.name.isNotEmpty ? profile.name : profile.slug} → $attachTarget',
          onCancel: cancelRun,
        );
    if (profile.password.isNotEmpty) {
      _runSlug = profile.slug;
      unawaited(
        ref
            .read(automationSecretsProvider)
            .store(profile.slug, profile.password),
      );
    }
    _proc = await backend.startAttachRun(
      path,
      workDir,
      attachTarget,
      environment: await _secretEnv(profile, path),
    );
    _wire(_proc!, run, workDir);
  }

  /// Resumes the newest unfinished run under the current VM dir —
  /// the engine re-enters at the first incomplete step.
  Future<void> resume() async {
    final run = state.run;
    final vmDir = _vmDir(run);
    if (run == null || vmDir == null) return;
    final backend = ref.read(automationBackendProvider);
    _op = ref
        .read(activityProvider.notifier)
        .start(
          OperationKind.automation,
          run.profileName.isNotEmpty ? run.profileName : run.vmName,
          onCancel: cancelRun,
        );
    // GUEST-06: the password the original run used lives in the
    // keyring under the profile slug — re-inject it as password_env.
    final slug = AutomationProfile.slugify(
      run.profileName.isNotEmpty ? run.profileName : run.vmName,
    );
    final stored = await ref.read(automationSecretsProvider).lookup(slug);
    if (stored != null) _runSlug = slug;
    _proc = await backend.resumeRun(
      vmDir,
      environment: await _resumeEnv(stored, state.profilePath),
    );
    run.status = AutomationRunStatus.running;
    _wire(_proc!, run, _workDirOf(vmDir));
  }

  /// Journal-level cancel: flags the run's op entry so the runner
  /// aborts at the next step boundary and tears down its own QEMU.
  /// Falls back to killing the quickprovision process when the journal
  /// entry cannot be located yet (run still pre-launch).
  Future<void> cancelRun() async {
    final run = state.run;
    final proc = _proc;
    if (run == null || run.isTerminal) return;
    var cancelled = false;
    final vmDir = _vmDir(run);
    if (vmDir != null) {
      try {
        final vm = run.vmName;
        if (vm.isNotEmpty) {
          final ops = await ref.read(backendProvider).listOperations(vm);
          for (final op in ops.reversed) {
            if ('${op.type}' == 'quickprovision' &&
                '${op.state}' != 'completed') {
              await ref
                  .read(backendProvider)
                  .cancelOperation(vm, '${op.operationId}');
              cancelled = true;
              break;
            }
          }
        }
        if (!cancelled) {
          final opsDir = Directory(p.join(vmDir, 'ops'));
          if (opsDir.existsSync()) {
            final files =
                opsDir
                    .listSync()
                    .whereType<File>()
                    .where((f) => f.path.endsWith('.json'))
                    .toList()
                  ..sort(
                    (a, b) =>
                        b.lastModifiedSync().compareTo(a.lastModifiedSync()),
                  );
            for (final f in files) {
              final decoded = jsonDecode(f.readAsStringSync());
              if (decoded is Map && '${decoded['type']}' == 'quickprovision') {
                final id = p.basenameWithoutExtension(f.path);
                final r = await ref
                    .read(automationBackendProvider)
                    .cancel(vmDir, id);
                cancelled = r.exitCode == 0;
                break;
              }
            }
          }
        }
      } catch (e, st) {
        AppLog.backendContract.info(
          'automation cancel: journal path failed ($e)\n$st',
        );
      }
    }
    if (!cancelled) proc?.kill();
  }

  /// AUT-EVI-003: re-hashes every file listed in the run's sealed
  /// SHA256SUMS and reports per-file status. Null when the engine is
  /// too old to know `verify-artifacts` or the manifest is missing.
  Future<AutomationIntegrityResult?> verifyArtifacts() {
    final run = state.run;
    if (run == null) return Future.value();
    final dir = run.artifactDirectory.isNotEmpty
        ? run.artifactDirectory
        : run.artifactsDir;
    if (dir.isEmpty) return Future.value();
    return ref.read(automationBackendProvider).verifyArtifacts(dir);
  }

  /// AUT-STA-004: polls the ops journal for one discovered run — the
  /// engine's `status` verdict is independent of any live stdout
  /// stream, so it also answers "is this external run still alive?"
  /// after a GUI restart. Null on transport/parse failure.
  Future<AutomationOpStatus?> externalStatus(AutomationRunSummary s) {
    if (s.opId.isEmpty) return Future.value();
    return ref.read(automationBackendProvider).status(s.vmDir, s.opId);
  }

  /// AUT-TOML-001/002: stores hand-edited TOML as the profile source
  /// of truth; pass null to hand control back to the structured form.
  /// Refused while a run is in flight — the launched profile is
  /// immutable (AUT-LIF-002).
  void setRawToml(String? toml, {bool modified = true}) {
    final run = state.run;
    if (run != null && !run.isTerminal) return;
    state = state.copyWith(rawToml: () => toml, rawTomlModified: modified);
  }

  /// AUT-RUN-004: `vmDir|runId` dedupe key for the hidden-runs pref.
  static String _runKey(AutomationRunSummary s) => '${s.vmDir}|${s.runId}';

  Future<Set<String>> _hiddenRunKeys() async {
    final raw = await ref
        .read(preferencesRepositoryProvider)
        .getAs<String>(prefAutomationHiddenRuns);
    if (raw == null || raw.isEmpty) return {};
    try {
      final list = jsonDecode(raw);
      if (list is! List) return {};
      return {for (final k in list) '$k'};
    } on FormatException {
      return {};
    }
  }

  Future<void> _saveHiddenRunKeys(Set<String> keys) => ref
      .read(preferencesRepositoryProvider)
      .set(prefAutomationHiddenRuns, jsonEncode(keys.toList()));

  /// AUT-RUN-004: hide a discovered run from the list — persisted,
  /// reversible via [showHiddenRuns], never touches the evidence.
  Future<void> hideExternalRun(AutomationRunSummary s) async {
    final keys = await _hiddenRunKeys()
      ..add(_runKey(s));
    await _saveHiddenRunKeys(keys);
    state = state.copyWith(
      externalRuns: [
        for (final r in state.externalRuns)
          if (_runKey(r) != _runKey(s)) r,
      ],
      hiddenRunKeys: keys,
    );
  }

  /// AUT-RUN-004: unhide every hidden run and rescan the last work
  /// dir discoverRuns() scanned.
  Future<void> showHiddenRuns() async {
    await _saveHiddenRunKeys({});
    state = state.copyWith(hiddenRunKeys: {});
    if (_lastWorkDir.isNotEmpty) await discoverRuns(_lastWorkDir);
  }

  // ── Run discovery (AUT-DISC / AUT-BASE) ────────────────────────
  //
  // discoverRuns used to spawn one `quickprovision list` per VM dir
  // plus one `status` per run with an opId — O(VMs + runs) processes
  // every 30 s. The redesign keeps the same engine contract (the
  // aggregated `discover` op is engine-side work, AUT-DISC-002) but
  // makes the GUI side cheap and honest:
  //
  //  • single-flight + coalescing — overlapping triggers collapse
  //    into at most one follow-up scan (AUT-DISC-004);
  //  • bounded-concurrency pools for both phases (AUT-DISC-005);
  //  • terminal journal verdicts are sticky — cached by run identity
  //    so steady-state scans cost zero status() processes
  //    (AUT-DISC-003);
  //  • async filesystem I/O only — a huge workdir never stalls the
  //    UI isolate;
  //  • per-scan metrics on AppLog.perf (AUT-BASE-002);
  //  • adaptive interval — unchanged scans back off 30s→60s→120s.

  bool _discoveryInFlight = false;
  bool _discoveryPending = false;

  /// Terminal journal verdicts by run identity — sticky by nature,
  /// so re-polling them every scan is pure waste. Keyed
  /// `vmDir|runId|opId|updatedAt`: a state.json save bumps updatedAt
  /// and forces one fresh verdict, everything else is free.
  final Map<String, String> _terminalJournalCache = {};

  /// AUT-DISC-006: consecutive scans that changed nothing — drives
  /// [discoveryDelay]. Reset by any scan that finds a difference and
  /// by manual refreshes.
  int _discoveryIdleScans = 0;

  /// How long the found-runs card waits between scans. 30 s while
  /// things change, backing off to 120 s when quiet, ±10 % jitter so
  /// several windows don't rescan in lockstep.
  Duration get discoveryDelay {
    final secs = switch (_discoveryIdleScans) {
      <= 0 => 30,
      1 => 60,
      _ => 120,
    };
    final jitter = secs * 0.1 * (_discoveryIdleScans.isEven ? 1 : -1);
    return Duration(seconds: (secs + jitter).round());
  }

  /// AUT-RUN-004: scans the work dir's VM folders for provision runs
  /// created outside this session (CLI, batch, prov-e2e) and stores
  /// them for the "found runs" section. Read-only — never resumes,
  /// cancels or modifies anything by itself. [manual] marks a user
  /// refresh: it resets the adaptive backoff.
  Future<void> discoverRuns(String workDir, {bool manual = false}) async {
    // A different workdir means a different run population — cached
    // journal verdicts keyed on the old dirs' absolute paths are
    // dead weight (and would linger for the whole session).
    if (workDir != _lastWorkDir) _terminalJournalCache.clear();
    _lastWorkDir = workDir;
    if (manual) _discoveryIdleScans = 0;
    if (_discoveryInFlight) {
      // Coalesce: one follow-up scan after the current one finishes.
      _discoveryPending = true;
      return;
    }
    _discoveryInFlight = true;
    try {
      do {
        _discoveryPending = false;
        await _discoverRunsOnce(workDir, manual: manual);
      } while (_discoveryPending);
    } finally {
      _discoveryInFlight = false;
    }
  }

  /// Bounded-concurrency map — at most [limit] futures in flight,
  /// results in input order. The index hand-off is race-free on a
  /// single isolate (check+increment is synchronous).
  static Future<List<R>> _mapPool<T, R>(
    List<T> items,
    int limit,
    Future<R> Function(T item) fn,
  ) async {
    final out = List<R?>.filled(items.length, null);
    var next = 0;
    Future<void> worker() async {
      while (next < items.length) {
        final i = next++;
        out[i] = await fn(items[i]);
      }
    }

    final workers = limit < items.length ? limit : items.length;
    await Future.wait([for (var i = 0; i < workers; i++) worker()]);
    return [for (final r in out) r as R];
  }

  static bool _journalTerminal(String state) =>
      state == 'completed' || state == 'failed' || state == 'cancelled';

  static String _journalKey(AutomationRunSummary s) =>
      '${s.vmDir}|${s.runId}|${s.opId}|${s.updatedAt}';

  Future<void> _discoverRunsOnce(String workDir, {bool manual = false}) async {
    final sw = Stopwatch()..start();
    final backend = ref.read(automationBackendProvider);
    final hidden = await _hiddenRunKeys();
    var failures = 0;

    // Phase 0 — enumerate VM dirs with async I/O. Symlinked entries
    // surface as Link (not Directory) and are skipped: a linked "VM"
    // could point outside the workdir.
    final vmDirs = <String>[];
    try {
      final root = Directory(workDir);
      // Async traversal is deliberate (AUT-DISC-004): sync listing
      // froze the UI on large workdirs.
      // ignore: avoid_slow_async_io
      if (await root.exists()) {
        await for (final e in root.list(followLinks: false)) {
          if (e is Directory) vmDirs.add(e.path);
        }
      }
    } catch (_) {
      failures++;
    }
    vmDirs.sort();

    // Phase 1 — discovery: bounded pool of `list` processes. Each
    // dir's failure is isolated — one unreadable VM hides nothing.
    final perDir = await _mapPool(vmDirs, 6, (dir) async {
      try {
        return await backend.listRuns(dir);
      } catch (_) {
        failures++;
        return const <AutomationRunSummary>[];
      }
    });
    final found = [for (final r in perDir) ...r];

    // AUT-RUN-004: most recently updated first — updatedAt is the
    // engine's last state save; runId's embedded timestamp is the
    // fallback for pre-timestamp engines.
    found.sort((a, b) {
      final au = a.updatedAt.isNotEmpty ? a.updatedAt : a.runId;
      final bu = b.updatedAt.isNotEmpty ? b.updatedAt : b.runId;
      return bu.compareTo(au);
    });

    // Phase 2 — selective enrichment (AUT-RUN-005): the ops journal
    // is the authority on whether a "running" summary is alive or
    // dead. Terminal verdicts are sticky → cached; completed runs
    // and cache hits cost zero status() processes; only live-looking
    // runs pay one poll each, in a bounded pool.
    final toPoll = <int>[];
    var cachedHits = 0;
    for (var i = 0; i < found.length; i++) {
      final s = found[i];
      if (s.opId.isEmpty || s.isTerminal) continue;
      // AUT-DISC-003b: newer engines emit the journal verdict inline
      // in `list` — a terminal one is authoritative (it IS the
      // ops/<id>.json `status` would read) so it costs zero polls
      // and seeds the cache for scans against older payloads too.
      if (_journalTerminal(s.journalState)) {
        _terminalJournalCache[_journalKey(s)] = s.journalState;
        cachedHits++;
        continue;
      }
      final key = _journalKey(s);
      final cached = _terminalJournalCache[key];
      if (cached != null) {
        cachedHits++;
        if (cached != s.journalState) {
          found[i] = s.copyWith(journalState: cached);
        }
      } else {
        toPoll.add(i);
      }
    }
    var statusCalls = 0;
    await _mapPool(toPoll, 4, (i) async {
      statusCalls++;
      final s = found[i];
      final st = await backend.status(s.vmDir, s.opId);
      if (st == null) return; // transport failure — leave as listed
      if (_journalTerminal(st.state)) {
        _terminalJournalCache[_journalKey(s)] = st.state;
      }
      found[i] = s.copyWith(journalState: st.state);
    });

    found.removeWhere((s) => hidden.contains(_runKey(s)));

    // AUT-DISC-006: backoff bookkeeping — identical snapshots mean
    // nothing changed; the card stretches its interval. A manual
    // refresh is user-driven, not evidence of quiet: it never feeds
    // the idle counter (the entry reset already zeroed it).
    final prev = state.externalRuns;
    final changed =
        prev.length != found.length ||
        [for (var i = 0; i < found.length && i < prev.length; i++) i]
            .any((i) => found[i] != prev[i]);
    if (!manual) {
      _discoveryIdleScans = changed ? 0 : _discoveryIdleScans + 1;
    }

    state = state.copyWith(
      externalRuns: found,
      hiddenRunKeys: hidden,
      discoveryFailures: failures,
    );
    // AUT-BASE-002: process counts are the metric that matters —
    // the aggregated engine op (AUT-DISC-002) is what takes the
    // per-dir `list` calls to O(1).
    AppLog.perf.fine(
      'automation.discovery vmDirs=${vmDirs.length} '
      'listCalls=${vmDirs.length} statusCalls=$statusCalls '
      'cached=$cachedHits found=${found.length} '
      'failures=$failures durationMs=${sw.elapsedMilliseconds}',
    );
  }

  /// Resumes a discovered external run by its VM dir — the engine
  /// re-enters at the first incomplete step (AUT-RUN-006). Refused
  /// while another run is in flight (AUT-LIF-003).
  Future<void> resumeExternal(AutomationRunSummary summary) async {
    final active = state.run;
    if (active != null && !active.isTerminal) return;
    final backend = ref.read(automationBackendProvider);
    _op = ref
        .read(activityProvider.notifier)
        .start(
          OperationKind.automation,
          summary.profile.isNotEmpty
              ? p.basenameWithoutExtension(summary.profile)
              : summary.runId,
          onCancel: cancelRun,
        );
    // GUEST-06/AUT-RUN-006: a run started by this GUI still has its
    // password in the keyring — resolve the env var name the profile
    // declares (custom password_env honoured, not just the default).
    final slug = AutomationProfile.slugify(
      p.basenameWithoutExtension(summary.profile).isNotEmpty
          ? p.basenameWithoutExtension(summary.profile)
          : summary.runId,
    );
    final stored = await ref.read(automationSecretsProvider).lookup(slug);
    if (stored != null) _runSlug = slug;
    _proc = await backend.resumeRun(
      summary.vmDir,
      environment: await _resumeEnv(stored, summary.profile),
    );
    final run = AutomationRun()
      ..runId = summary.runId
      ..vmName = p.basename(summary.vmDir)
      ..vmDir = summary.vmDir
      ..artifactsDir = summary.artifactsDir
      ..status = AutomationRunStatus.running;
    state = AutomationUiState(
      plan: state.plan,
      profilePath: state.profilePath,
      run: run,
      log: state.log,
      rawToml: state.rawToml,
      rawTomlModified: state.rawTomlModified,
      externalRuns: state.externalRuns,
    );
    _wire(_proc!, run, _workDirOf(summary.vmDir));
  }

  /// AUT-MID-002/003: re-apply a profile's provisioning to an
  /// installed guest — the engine runs provision+verify over SSH
  /// with the profile's own credentials (the ephemeral run key is
  /// deleted at seal by design). [profilePath] is the TOML,
  /// [vmDir] the VM runtime dir, [runId] optionally pins which
  /// completed run lends its sshPort. Refused while another run is
  /// in flight (AUT-LIF-003).
  Future<void> reconfigure({
    required String profilePath,
    required String vmDir,
    String runId = '',
    String label = '',
  }) async {
    final active = state.run;
    if (active != null && !active.isTerminal) return;
    if (profilePath.isEmpty || vmDir.isEmpty) return;
    final backend = ref.read(automationBackendProvider);
    _op = ref
        .read(activityProvider.notifier)
        .start(
          OperationKind.automation,
          label.isNotEmpty ? label : 'reconfigure',
          onCancel: cancelRun,
        );
    // GUEST-06: same keyring path as resume — the profile's
    // password_env var name is scraped from the TOML itself.
    final slug = AutomationProfile.slugify(
      p.basenameWithoutExtension(profilePath),
    );
    final stored = await ref.read(automationSecretsProvider).lookup(slug);
    if (stored != null) _runSlug = slug;
    _proc = await backend.reconfigureRun(
      profilePath,
      vmDir,
      environment: await _resumeEnv(stored, profilePath),
      runId: runId,
    );
    final run = AutomationRun()
      ..vmName = p.basename(vmDir)
      ..vmDir = vmDir
      ..status = AutomationRunStatus.running;
    state = AutomationUiState(
      plan: state.plan,
      profilePath: profilePath,
      run: run,
      log: state.log,
      externalRuns: state.externalRuns,
      hiddenRunKeys: state.hiddenRunKeys,
    );
    _wire(_proc!, run, _workDirOf(vmDir));
  }

  /// Reconfigure the run currently displayed — only meaningful once
  /// it completed and its profile TOML is still on disk.
  Future<void> reconfigureCurrent() {
    final run = state.run;
    final profilePath = state.profilePath;
    final vmDir = _vmDir(run);
    if (run == null ||
        run.status != AutomationRunStatus.completed ||
        profilePath == null ||
        profilePath.isEmpty ||
        vmDir == null) {
      return Future.value();
    }
    return reconfigure(
      profilePath: profilePath,
      vmDir: vmDir,
      label: run.profileName.isNotEmpty ? run.profileName : run.vmName,
    );
  }

  /// Convenience for a discovered run — reuses the profile path the
  /// original run recorded in its state.json and pins --run to it.
  Future<void> reconfigureExternal(AutomationRunSummary s) {
    if (s.profile.isEmpty || s.vmDir.isEmpty) return Future.value();
    return reconfigure(
      profilePath: s.profile,
      vmDir: s.vmDir,
      runId: s.runId,
      label: p.basenameWithoutExtension(s.profile),
    );
  }

  /// Clears the run view back to the profile form.
  void reset() {
    _statusTimer?.cancel();
    _recheckTimer?.cancel();
    state = const AutomationUiState();
  }

  /// `recheck_interval_min` — degradation watch: once a run (or its
  /// reconfigure) completes, re-apply provisioning on the live VM at
  /// the declared cadence. The reconfigured run emits the same
  /// interval in its own run.started, so the watch re-arms itself.
  void _scheduleRecheck(AutomationRun run) {
    _recheckTimer?.cancel();
    final mins = run.recheckIntervalMin;
    if (mins <= 0) return;
    // AUT-RECHECK-001: honest copy — this is a session watch: the
    // Timer lives in this process and dies with the app.
    _log('session re-verify every ${mins}m (stops when Quickgui closes)');
    _recheckTimer = Timer(Duration(minutes: mins), () {
      // reconfigureCurrent() no-ops unless the displayed run is still
      // completed with its profile on disk — a manual reconfigure or
      // a new run already detached this timer.
      unawaited(reconfigureCurrent());
    });
  }

  /// AUT-STA-004/005: adaptive status poll — every 3 s while a run is
  /// live, the ops journal (engine authority) is queried for the
  /// run's own opId once `plan.resolved` reveals it. A terminal
  /// journal verdict that survives two polls while the event stream
  /// still shows the run alive means the stream lost the ending —
  /// the journal wins and the run is reconciled to its verdict.
  /// AUT-STA-004: pause/resume the journal status poll — driven by the
  /// page's WidgetsBindingObserver so a hidden window stops querying.
  set pollingPaused(bool paused) => _pollingPaused = paused;

  void _startStatusPoll(AutomationRun run) {
    _statusTimer?.cancel();
    _statusMisses = 0;
    _journalTerminalSeen = 0;
    _statusTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!_pollingPaused) unawaited(_pollStatus(run));
    });
  }

  /// AUT-STA-004: manual Refresh — runs one status poll immediately
  /// instead of waiting for the next 3 s tick.
  Future<void> refreshStatus(AutomationRun run) => _pollStatus(run);

  Future<void> _pollStatus(AutomationRun run) async {
    if (run.isTerminal || run.opId.isEmpty || run.vmDir.isEmpty) {
      if (run.isTerminal) {
        _statusTimer?.cancel();
      }
      return;
    }
    final st = await ref
        .read(automationBackendProvider)
        .status(run.vmDir, run.opId);
    if (st == null) {
      // Transport/parse failure is not a run failure — count misses
      // and surface "status unavailable" once, never mark the run.
      if (++_statusMisses == 5) {
        _log('status unavailable — ops journal unreachable');
      }
      return;
    }
    _statusMisses = 0;
    run.lastStatusAt = DateTime.now();
    // Tick every poll so the "updated …" indicator stays honest —
    // active runs already rebuild on step.progress traffic.
    _tick(run);
    if (run.journalState != st.state) {
      run.journalState = st.state;
    }
    if (!st.isTerminal) {
      _journalTerminalSeen = 0;
      return;
    }
    if (++_journalTerminalSeen < 2) {
      return; // outlive the opDone→run.completed gap
    }
    _statusTimer?.cancel();
    if (run.isTerminal) return;
    // Journal is the recovery source: the stream never delivered a
    // terminal event, so adopt the journal verdict.
    switch (st.state) {
      case 'completed':
        run.status = AutomationRunStatus.completed;
        run.progress = 1;
      case 'cancelled':
        run.status = AutomationRunStatus.cancelled;
      case 'failed':
        run.status = AutomationRunStatus.failed;
        run.errorCode = run.errorCode.isEmpty
            ? 'JOURNAL_FAILED'
            : run.errorCode;
        run.error = run.error.isEmpty
            ? 'ops journal reports failed — event stream ended early'
            : run.error;
      default:
        return;
    }
    _log('journal verdict ${st.state} — stream had no terminal event');
    _tick(run);
    final op = _op;
    if (op != null && !op.isTerminal) {
      _finish(
        run.status == AutomationRunStatus.completed
            ? const OperationState.succeeded(null)
            : run.status == AutomationRunStatus.cancelled
            ? const OperationState.cancelled()
            : OperationState.failed(
                code: 'quickprovision.${run.errorCode.toLowerCase()}',
                message: run.error,
              ),
      );
    }
  }

  /// The VM's runtime dir (holds `.quickprovision/` and `ops/`): derived
  /// from the emitted conf path — flat layout puts the conf next to
  /// the workdir root, nested inside `<vm>/<vm>.conf`.
  String? _vmDir(AutomationRun? run) {
    if (run == null) return null;
    if (run.vmDir.isNotEmpty) return run.vmDir;
    if (run.confPath.isEmpty || run.vmName.isEmpty) return null;
    final dir = p.dirname(run.confPath);
    return p.basename(dir) == run.vmName ? dir : p.join(dir, run.vmName);
  }

  String _workDirOf(String vmDir) => p.dirname(vmDir);

  void _wire(RunningProc proc, AutomationRun run, String workDir) {
    // Any new process wiring supersedes a pending re-verify — the
    // incoming run re-arms its own on completion.
    _recheckTimer?.cancel();
    final outLines = proc.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    _stdoutSub = outLines.listen((line) {
      final ev = AutomationEvent.parse(line.trim());
      if (ev == null) {
        _log('… $line');
        return;
      }
      run.apply(ev);
      _log(ev.describe());
      if (ev.type == AutomationEvent.runCompleted && _op != null) {
        _finish(const OperationState.succeeded(null));
        _scheduleRecheck(run);
      } else if (ev.type == AutomationEvent.runFailed && _op != null) {
        _finish(
          run.status == AutomationRunStatus.cancelled
              ? const OperationState.cancelled()
              : OperationState.failed(
                  code: 'quickprovision.${run.errorCode.toLowerCase()}',
                  message: run.error,
                ),
        );
      } else {
        _tick(run);
      }
    });
    _stderrSub = proc.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) => _log('! $line'));
    _startStatusPoll(run);
    unawaited(
      proc.exitCode.then((code) {
        if (!run.isTerminal) {
          run.error = 'quickprovision exited (rc=$code) before finishing';
          run.errorCode = 'EXIT_$code';
          run.status = AutomationRunStatus.failed;
          _log(run.error);
        }
        final op = _op;
        if (run.isTerminal && op != null && !op.isTerminal) {
          _finish(
            run.status == AutomationRunStatus.completed && code == 0
                ? const OperationState.succeeded(null)
                : run.status == AutomationRunStatus.cancelled
                ? const OperationState.cancelled()
                : OperationState.failed(
                    code: 'quickprovision.${run.errorCode.toLowerCase()}',
                    message: run.error,
                  ),
          );
        }
      }),
    );
  }

  void _tick(AutomationRun run) {
    final op = _op;
    if (op == null || op.isTerminal) return;
    final step = run.currentStep;
    ref
        .read(activityProvider.notifier)
        .update(
          op,
          OperationState.running(
            progress: run.progress,
            line: step == null ? null : '${step.id} (${step.index})',
          ),
        );
    // AUT-PERF-002: no log copy here — _log() already swapped in a
    // fresh list for this event; copying ≤200 strings per tick was
    // pure churn on progress-heavy streams.
    state = state.copyWith(run: run);
  }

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
    if (profile.password.isNotEmpty) {
      env[profile.passwordEnvVar] = profile.password;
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
    if (secret != null && secret.isNotEmpty) {
      env[_profilePasswordEnv(profilePath)] = secret;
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
      if (s != null && s.isNotEmpty) env[v] = s;
    }
  }

  /// Reads `env = ["VAR", …]` out of a profile TOML — the same
  /// regex-on-file trick as [_profilePasswordEnv], which keeps
  /// external/hand-written profiles working.
  List<String> _declaredEnvVars(String? profilePath) {
    if (profilePath == null || profilePath.isEmpty) return const [];
    try {
      final m = RegExp(
        r'^\s*env\s*=\s*\[([^\]]*)\]',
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
  /// yields the default var.
  String _profilePasswordEnv(String? profilePath) {
    const fallback = AutomationProfile.defaultPasswordEnvVar;
    if (profilePath == null || profilePath.isEmpty) return fallback;
    try {
      final m = RegExp(r'password_env\s*=\s*"([^"]+)"')
          .firstMatch(File(profilePath).readAsStringSync());
      final v = m?.group(1) ?? '';
      return v.isEmpty ? fallback : v;
    } catch (_) {
      return fallback;
    }
  }

  void _finish(OperationState<Object?> next) {
    _statusTimer?.cancel();
    final op = _op;
    if (op == null || op.isTerminal) return;
    ref.read(activityProvider.notifier).update(op, next);
    _op = null;
    // A sealed VM no longer needs its install password in the keyring;
    // failures keep it so resume still works.
    final slug = _runSlug;
    if (next is OperationSucceeded && slug != null) {
      _runSlug = null;
      unawaited(ref.read(automationSecretsProvider).clear(slug));
    }
    state = state.copyWith(run: state.run);
  }

  void _log(String line) {
    final log = [...state.log, line];
    var dropped = state.logDropped;
    var kept = log;
    if (log.length > _logLimit) {
      dropped += log.length - _logLimit;
      kept = log.sublist(log.length - _logLimit);
    }
    state = state.copyWith(log: kept, logDropped: dropped);
  }
}

/// The automation page's controller — survives navigation so an
/// in-flight run is still visible when the user comes back.
final automationControllerProvider =
    NotifierProvider<AutomationController, AutomationUiState>(
      AutomationController.new,
    );

/// Working directory where generated profiles and VMs live — the same
/// pref the rest of the app uses, defaulting to the process cwd.
final automationWorkDirProvider = FutureProvider<String>((ref) async {
  final prefs = ref.read(preferencesRepositoryProvider);
  final pref = await prefs.getAs<String>(prefWorkingDirectory);
  return pref ?? await ref.watch(workingDirectoryProvider);
});
