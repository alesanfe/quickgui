part of 'automation_providers.dart';

/// AUT-STA-004/005: adaptive status poll — the ops-journal watchdog
/// for a live run. Owns the 3 s timer, the single-flight guard, the
/// transport-miss accounting and the terminal-verdict reconciliation
/// so the controller only forwards UI-facing callbacks (log/tick/
/// finish/op-activity/paused). A terminal journal verdict that
/// survives two polls while the event stream still shows the run
/// alive means the stream lost the ending — the journal wins and the
/// run is reconciled to its verdict.
class _RunStatusWatcher {
  _RunStatusWatcher(
    this._ref, {
    required void Function(String line) log,
    required void Function(AutomationRun run) tick,
    required void Function(OperationState<Object?> next) finish,
    required bool Function() opActive,
    required bool Function() paused,
  }) : _logLine = log,
       _tickRun = tick,
       _finishOp = finish,
       _opIsActive = opActive,
       _isPaused = paused;

  final Ref _ref;
  final void Function(String line) _logLine;
  final void Function(AutomationRun run) _tickRun;
  final void Function(OperationState<Object?> next) _finishOp;
  final bool Function() _opIsActive;
  final bool Function() _isPaused;

  /// Transport misses tolerated before surfacing "status unavailable"
  /// once — a flickering engine must not spam the log.
  static const _missLogThreshold = 5;

  /// Consecutive identical terminal verdicts required before the
  /// journal wins over a still-live stream — outlives the
  /// opDone→run.completed gap.
  static const _terminalConfirmations = 2;

  Timer? _timer;
  int _misses = 0;
  int _terminalSeen = 0;
  bool _inFlight = false;

  /// Arms the 3 s poll for [run]. A terminal journal verdict that
  /// survives two polls while the event stream still shows the run
  /// alive means the stream lost the ending — the journal wins and
  /// the run is reconciled to its verdict.
  void start(AutomationRun run) {
    _timer?.cancel();
    _misses = 0;
    _terminalSeen = 0;
    _timer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!_isPaused()) unawaited(poll(run));
    });
  }

  void cancel() => _timer?.cancel();

  /// One status poll — the engine's `status` verdict is independent
  /// of the live stdout stream, so it also answers "is this run
  /// still alive?" when the stream goes quiet.
  Future<void> poll(AutomationRun run) async {
    if (run.isTerminal || run.opId.isEmpty || run.vmDir.isEmpty) {
      if (run.isTerminal) {
        _timer?.cancel();
      }
      return;
    }
    // AUT-STA-006: single-flight — the 3 s timer and a manual
    // refresh can overlap a slow status(); a wedged engine must not
    // pile up quickprovision processes. Only the await below yields,
    // so guarding that window covers the whole poll.
    if (_inFlight) return;
    _inFlight = true;
    AutomationOpStatus? st;
    try {
      st = await _ref
          .read(automationBackendProvider)
          .status(run.vmDir, run.opId);
    } catch (_) {
      // A throwing transport is the same "status unavailable" as a
      // null result — the 3 s poll timer runs this unawaited, so a
      // propagation would escape the zone on every tick.
      st = null;
    } finally {
      _inFlight = false;
    }
    if (st == null) {
      // Transport/parse failure is not a run failure — count misses
      // and surface "status unavailable" once, never mark the run.
      if (++_misses == _missLogThreshold) {
        _logLine('status unavailable — ops journal unreachable');
      }
      return;
    }
    _misses = 0;
    run.lastStatusAt = clock.now();
    // Tick every poll so the "updated …" indicator stays honest —
    // active runs already rebuild on step.progress traffic.
    _tickRun(run);
    if (run.journalState != st.state) {
      run.journalState = st.state;
    }
    if (!st.isTerminal) {
      _terminalSeen = 0;
      return;
    }
    if (++_terminalSeen < _terminalConfirmations) {
      return; // outlive the opDone→run.completed gap
    }
    _timer?.cancel();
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
    _logLine('journal verdict ${st.state} — stream had no terminal event');
    _tickRun(run);
    if (_opIsActive()) {
      _finishOp(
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
}
