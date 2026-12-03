part of 'automation_providers.dart';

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
  bool _statusInFlight = false;

  _AutomationDiscovery? _discoverySvc;

  _AutomationDiscovery get _discovery =>
      _discoverySvc ??= _AutomationDiscovery(ref);

  /// AUT-STA-004: the page suspends journal polling while the app is
  /// hidden/minimized — the 3 s timer keeps ticking but skips the
  /// status() call; manual refresh still works.
  /// AUT-STA-004: pause/resume the journal status poll — driven by the
  /// page's WidgetsBindingObserver so a hidden window stops querying.
  bool pollingPaused = false;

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
    // rides into the child process below. `_runSlug` is per-run state:
    // a passwordless profile must clear it or its success would wipe
    // the previous profile's keyring entry on _finish.
    _runSlug = null;
    if (profile.password.isNotEmpty) {
      _runSlug = profile.slug;
      unawaitedLogged(
        ref
            .read(automationSecretsProvider)
            .store(profile.slug, profile.password),
        AppLog.filesystem,
        'failed to store automation secret',
      );
    }
    try {
      _proc = await backend.startRun(
        path,
        workDir,
        environment: await _secretEnv(profile, path),
      );
    } catch (e) {
      _failSpawn(e, run);
      rethrow;
    }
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
    _runSlug = null;
    if (profile.password.isNotEmpty) {
      _runSlug = profile.slug;
      unawaitedLogged(
        ref
            .read(automationSecretsProvider)
            .store(profile.slug, profile.password),
        AppLog.filesystem,
        'failed to store automation secret',
      );
    }
    try {
      _proc = await backend.startAttachRun(
        path,
        workDir,
        attachTarget,
        environment: await _secretEnv(profile, path),
      );
    } catch (e) {
      _failSpawn(e, run);
      rethrow;
    }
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
    try {
      final stored = await ref.read(automationSecretsProvider).lookup(slug);
      _runSlug = stored == null ? null : slug;
      _proc = await backend.resumeRun(
        vmDir,
        environment: await _resumeEnv(stored, state.profilePath),
      );
    } catch (e) {
      _failSpawn(e);
      rethrow;
    }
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
        // Name-keyed calls append `.conf` — prefer the run's recorded
        // conf path so pooled VMs resolve outside the primary dir.
        final vm = run.confPath.isNotEmpty
            ? p.withoutExtension(run.confPath)
            : run.vmName;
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

  /// AUT-RUN-004: hide a discovered run from the list — persisted,
  /// reversible via [showHiddenRuns], never touches the evidence.
  Future<void> hideExternalRun(AutomationRunSummary s) async {
    final keys = await _discovery.hiddenKeys()
      ..add(_runKey(s));
    await _discovery.saveHiddenKeys(keys);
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
    await _discovery.saveHiddenKeys({});
    state = state.copyWith(hiddenRunKeys: {});
    final last = _discovery.lastWorkDir;
    if (last.isNotEmpty) await discoverRuns(last);
  }

  /// How long the found-runs card waits between scans — backed off
  /// adaptively by the discovery service (30 s → 120 s when quiet).
  Duration get discoveryDelay => _discovery.scanDelay;

  /// AUT-RUN-004: scans the work dir's VM folders for provision runs
  /// created outside this session (CLI, batch, prov-e2e) and stores
  /// them for the "found runs" section. Read-only — never resumes,
  /// cancels or modifies anything by itself. [manual] marks a user
  /// refresh: it resets the adaptive backoff.
  Future<void> discoverRuns(String workDir, {bool manual = false}) =>
      _discovery.scan(
        workDir,
        manual: manual,
        previous: () => state.externalRuns,
        apply: (o) => state = state.copyWith(
          externalRuns: o.found,
          hiddenRunKeys: o.hiddenKeys,
          discoveryFailures: o.failures,
        ),
      );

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
    try {
      final stored = await ref.read(automationSecretsProvider).lookup(slug);
      _runSlug = stored == null ? null : slug;
      _proc = await backend.resumeRun(
        summary.vmDir,
        environment: await _resumeEnv(stored, summary.profile),
      );
    } catch (e) {
      _failSpawn(e);
      rethrow;
    }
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
    try {
      final stored = await ref.read(automationSecretsProvider).lookup(slug);
      _runSlug = stored == null ? null : slug;
      _proc = await backend.reconfigureRun(
        profilePath,
        vmDir,
        environment: await _resumeEnv(stored, profilePath),
        runId: runId,
      );
    } catch (e) {
      _failSpawn(e);
      rethrow;
    }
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
      // a new run already detached this timer. A failure is
      // best-effort noise, not a zone error.
      unawaitedLogged(
        reconfigureCurrent(),
        AppLog.backendProcess,
        'session re-verify',
      );
    });
  }

  /// AUT-STA-004/005: adaptive status poll — every 3 s while a run is
  /// live, the ops journal (engine authority) is queried for the
  /// run's own opId once `plan.resolved` reveals it. A terminal
  /// journal verdict that survives two polls while the event stream
  /// still shows the run alive means the stream lost the ending —
  /// the journal wins and the run is reconciled to its verdict.
  void _startStatusPoll(AutomationRun run) {
    _statusTimer?.cancel();
    _statusMisses = 0;
    _journalTerminalSeen = 0;
    _statusTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!pollingPaused) unawaited(_pollStatus(run));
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
    // AUT-STA-006: single-flight — the 3 s timer and a manual
    // refresh can overlap a slow status(); a wedged engine must not
    // pile up quickprovision processes. Only the await below yields,
    // so guarding that window covers the whole poll.
    if (_statusInFlight) return;
    _statusInFlight = true;
    AutomationOpStatus? st;
    try {
      st = await ref
          .read(automationBackendProvider)
          .status(run.vmDir, run.opId);
    } catch (_) {
      // A throwing transport is the same "status unavailable" as a
      // null result — the 3 s poll timer runs this unawaited, so a
      // propagation would escape the zone on every tick.
      st = null;
    } finally {
      _statusInFlight = false;
    }
    if (st == null) {
      // Transport/parse failure is not a run failure — count misses
      // and surface "status unavailable" once, never mark the run.
      if (++_statusMisses == 5) {
        _log('status unavailable — ops journal unreachable');
      }
      return;
    }
    _statusMisses = 0;
    run.lastStatusAt = clock.now();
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
    // allowMalformed: guest-side output can carry arbitrary bytes —
    // a strict decoder would kill the event subscription with an
    // unhandled stream error and stall the run's event flow.
    final outLines = proc.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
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
        .transform(const Utf8Decoder(allowMalformed: true))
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

  /// The engine process never started (missing binary, EACCES, a
  /// keyring read blowing up): close the queued activity op so the
  /// centre doesn't show a phantom run, and — when an optimistic run
  /// was already on screen — mark it failed with the reason. The
  /// caller rethrows so the UI still surfaces the error.
  void _failSpawn(Object error, [AutomationRun? run]) {
    _log('failed to launch quickprovision: $error');
    if (run != null) {
      run.error = 'failed to launch quickprovision: $error';
      run.errorCode = 'SPAWN';
      run.status = AutomationRunStatus.failed;
    }
    _finish(
      OperationState.failed(
        code: 'quickprovision.spawn',
        message: 'failed to launch quickprovision: $error',
      ),
    );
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
      unawaitedLogged(
        ref.read(automationSecretsProvider).clear(slug),
        AppLog.filesystem,
        'failed to clear automation secret',
      );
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
