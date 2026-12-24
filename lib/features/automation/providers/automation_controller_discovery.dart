part of 'automation_providers.dart';

/// AUT-RUN-004: `vmDir|runId` dedupe key for the hidden-runs pref.
String _runKey(AutomationRunSummary s) => '${s.vmDir}|${s.runId}';

/// One completed discovery scan — the controller applies it to state.
class _ScanOutcome {
  _ScanOutcome(this.found, this.hiddenKeys, this.failures);

  final List<AutomationRunSummary> found;
  final Set<String> hiddenKeys;
  final int failures;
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

/// Run-discovery service — owns the scan machinery, the terminal
/// journal cache and the hidden-run keyring so the controller only
/// applies outcomes to state. Read-only by design: never resumes,
/// cancels or modifies anything by itself.
class _AutomationDiscovery {
  _AutomationDiscovery(this._ref);

  final Ref _ref;

  bool _inFlight = false;
  bool _pending = false;

  /// Terminal journal verdicts by run identity — sticky by nature,
  /// so re-polling them every scan is pure waste. Keyed
  /// `vmDir|runId|opId|updatedAt`: a state.json save bumps updatedAt
  /// and forces one fresh verdict, everything else is free.
  final Map<String, String> _terminalJournalCache = {};

  /// AUT-DISC-006: consecutive scans that changed nothing — drives
  /// [scanDelay]. Reset by any scan that finds a difference and
  /// by manual refreshes.
  int _idleScans = 0;

  /// The last workdir a scan ran against — showHiddenRuns rescans it.
  String lastWorkDir = '';

  /// Scan interval ladder (seconds): scans that keep finding new or
  /// changed runs stay at [scanDelayActive]; each quiet scan steps
  /// down the ladder and holds at [scanDelayIdle]. A deterministic
  /// ±10 % jitter keeps several windows from rescanning in lockstep.
  static const scanDelayActive = 30;
  static const scanDelayBackoff = 60;
  static const scanDelayIdle = 120;
  static const _jitterPct = 0.1;

  /// How long the found-runs card waits between scans.
  Duration get scanDelay {
    final secs = switch (_idleScans) {
      <= 0 => scanDelayActive,
      1 => scanDelayBackoff,
      _ => scanDelayIdle,
    };
    final jitter = secs * _jitterPct * (_idleScans.isEven ? 1 : -1);
    return Duration(seconds: (secs + jitter).round());
  }

  Future<Set<String>> hiddenKeys() async {
    final raw = await _ref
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

  Future<void> saveHiddenKeys(Set<String> keys) => _ref
      .read(preferencesRepositoryProvider)
      .set(prefAutomationHiddenRuns, jsonEncode(keys.toList()));

  /// Single-flight + coalescing scan loop: overlapping triggers
  /// collapse into at most one follow-up scan (AUT-DISC-004).
  /// [previous] must return the caller's current externalRuns — the
  /// idle backoff compares each scan against it; [apply] receives
  /// every completed scan so the caller can write it to state.
  Future<void> scan(
    String workDir, {
    required List<AutomationRunSummary> Function() previous,
    required void Function(_ScanOutcome outcome) apply,
    bool manual = false,
  }) async {
    // A different workdir means a different run population — cached
    // journal verdicts keyed on the old dirs' absolute paths are
    // dead weight (and would linger for the whole session).
    if (workDir != lastWorkDir) _terminalJournalCache.clear();
    lastWorkDir = workDir;
    if (manual) _idleScans = 0;
    if (_inFlight) {
      // Coalesce: one follow-up scan after the current one finishes.
      _pending = true;
      return;
    }
    _inFlight = true;
    try {
      do {
        _pending = false;
        apply(await scanOnce(workDir, previous(), manual: manual));
      } while (_pending);
    } finally {
      _inFlight = false;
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

  /// One scan of the work dir's VM folders for provision runs created
  /// outside this session (CLI, batch, prov-e2e). [manual] marks a
  /// user refresh: it resets the adaptive backoff.
  Future<_ScanOutcome> scanOnce(
    String workDir,
    List<AutomationRunSummary> previous, {
    bool manual = false,
  }) async {
    final sw = Stopwatch()..start();
    final backend = _ref.read(automationBackendProvider);
    final hidden = await hiddenKeys();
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
        // asyncscan:deliberate — user-triggered flow, no widget test
        // pumps it; see test/architecture/no_async_scan_io_test.dart.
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
    final prev = previous;
    final changed =
        prev.length != found.length ||
        [for (var i = 0; i < found.length && i < prev.length; i++) i]
            .any((i) => found[i] != prev[i]);
    if (!manual) {
      _idleScans = changed ? 0 : _idleScans + 1;
    }

    // AUT-BASE-002: process counts are the metric that matters —
    // the aggregated engine op (AUT-DISC-002) is what takes the
    // per-dir `list` calls to O(1).
    AppLog.perf.fine(
      'automation.discovery vmDirs=${vmDirs.length} '
      'listCalls=${vmDirs.length} statusCalls=$statusCalls '
      'cached=$cachedHits found=${found.length} '
      'failures=$failures durationMs=${sw.elapsedMilliseconds}',
    );
    return _ScanOutcome(found, hidden, failures);
  }
}
