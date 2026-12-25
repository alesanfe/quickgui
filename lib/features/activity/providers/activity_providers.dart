import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/core/errors/app_failure_presenter.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/machines/application/structured_or_legacy.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/shared/models/operation_state.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
part 'activity_providers_history.dart';
part 'activity_providers_watch.dart';

/// Snapshot of the activity centre: in-flight operations plus the
/// persisted history of finished ones.
class ActivityState {
  const ActivityState({
    this.active = const [],
    this.history = const [],
    this.degradedStreams = const {},
  });

  /// Currently running/cancelling operations, newest first.
  final List<AppOperation> active;

  /// Finished operations, newest first (bounded).
  final List<OperationHistoryEntry> history;

  /// ACT-002: targets whose `--op-watch` push stream died while ops
  /// were still in flight. Live progress pauses for these targets —
  /// ops still complete via their own futures — and the activity
  /// centre surfaces the degradation instead of pretending the stream
  /// is healthy. Self-heals via bounded auto-resubscribe.
  final Set<String> degradedStreams;

  int get runningCount =>
      active.where((o) => o.state.isBusy || o.state is OperationRunning).length;
}

/// Tracks long-running operations so the UI can show a global activity
/// centre instead of per-page dialogs.
///
/// Persistence: finished ops are appended (bounded) to
/// [prefActivityHistory]; in-flight op descriptors are mirrored to
/// [prefActiveOperations] so a crash/restart can mark them interrupted
/// instead of silently losing them.
class ActivityController extends Notifier<ActivityState> {
  /// Fallback bounds used until [_restore] reads the persisted policy —
  /// they match the UiPreferences defaults so behaviour is identical
  /// for users who never opened the setting.
  static const _defaultRetentionDays = 30;
  static const _defaultMaxEntries = 100;

  var _seq = 0;
  int _retentionDays = _defaultRetentionDays;
  int _maxEntries = _defaultMaxEntries;

  /// ACT-001: history bounding — age window then entry cap, applied
  /// uniformly to every write path (restore, update, record, persist).
  List<OperationHistoryEntry> _boundedHistory(
    List<OperationHistoryEntry> entries,
  ) => applyActivityRetention(
    entries,
    maxEntries: _maxEntries,
    retentionDays: _retentionDays,
    now: clock.now(),
  );

  /// Live retention update from Settings — re-applies the policy to
  /// the in-memory history immediately (shrinking settings prune now,
  /// growing ones only stop future pruning).
  void configureRetention({required int days, required int maxEntries}) {
    _retentionDays = days < 0 ? 0 : days;
    _maxEntries = maxEntries < 1 ? 1 : maxEntries;
    final bounded = _boundedHistory(state.history);
    if (bounded.length != state.history.length) {
      state = ActivityState(
        active: state.active,
        history: bounded,
        degradedStreams: state.degradedStreams,
      );
    }
    unawaitedLogged(_persist(), AppLog.preferences, 'persist activity');
  }

  /// The initial restore kicked off by [build] — persistence paths
  /// await it so a write landing in the load gap cannot be clobbered
  /// by the restore's own pref writes (same policy as the settings
  /// controllers).
  Future<void>? _loaded;

  @override
  ActivityState build() {
    ref.onDispose(_disposeWatches);
    _loaded = _restore();
    unawaitedLogged(_loaded, AppLog.preferences, 'restore activity');
    return const ActivityState();
  }

  Future<void> _ensureLoaded() async {
    try {
      await _loaded;
    } catch (_) {}
  }

  void _disposeWatches() {
    for (final sub in _watchSubs.values) {
      unawaited(sub.cancel());
    }
    _watchSubs.clear();
    for (final timer in _watchRetryTimers.values) {
      timer.cancel();
    }
    _watchRetryTimers.clear();
    for (final timer in _autoRetryTimers.values) {
      timer.cancel();
    }
    _autoRetryTimers.clear();
    _watchAttempts.clear();
  }

  Future<void> _restore() async {
    final prefs = ref.read(preferencesRepositoryProvider);
    final historyRaw =
        await prefs.getAs<List<String>>(prefActivityHistory) ?? const [];
    final orphanedRaw =
        await prefs.getAs<List<String>>(prefActiveOperations) ?? const [];
    final history = <OperationHistoryEntry>[
      for (final raw in historyRaw) ?_decode(raw),
    ]..sort((a, b) => b.completedAt.compareTo(a.completedAt));
    // Operations that were still running when the app last exited can
    // never resume: their host process is gone or orphaned. Surface
    // them as interrupted so the user knows.
    final orphans = <OperationHistoryEntry>[
      for (final raw in orphanedRaw)
        if (_decode(raw) case final e?)
          OperationHistoryEntry(
            // Lineage survives the restart too — a retry interrupted
            // mid-flight must keep its place in the chain, or the
            // attempts budget loses count and the notification dedupe
            // key changes shape.
            id: e.id,
            kind: e.kind,
            target: e.target,
            startedAt: e.startedAt,
            completedAt: e.completedAt,
            status: OperationStatus.interrupted,
            message: e.message,
            retryOf: e.retryOf,
            backendOperationId: e.backendOperationId,
          ),
    ];
    // ACT-001: the persisted policy is the source of truth — read the
    // raw keys here (not UiPreferences state) so restore never races
    // the settings loader. Orphaned ops are recovery notices, not
    // finished work: they bypass the age window (a crash days ago is
    // still news) but stay under the entry cap for hygiene.
    _retentionDays =
        await prefs.getAs<int>(prefActivityRetentionDays) ??
        _defaultRetentionDays;
    _maxEntries =
        await prefs.getAs<int>(prefActivityMaxEntries) ?? _defaultMaxEntries;
    final bounded = [..._boundedHistory(history), ...orphans.take(_maxEntries)]
      ..sort((a, b) => b.completedAt.compareTo(a.completedAt));
    await prefs.set(prefActiveOperations, const <String>[]);
    await prefs.set(prefActivityHistory, [
      for (final e in bounded) jsonEncode(e.toJson()),
    ]);
    if (!ref.mounted) return;
    // `bounded` is already policy-filtered; entries that landed during
    // the async gap went through the bounded write paths — only the
    // count cap is still owed here.
    state = ActivityState(
      active: state.active,
      history: [...state.history, ...bounded].take(_maxEntries).toList(),
    );
    unawaitedLogged(reconcile(), AppLog.preferences, 'reconcile activity');
  }

  /// Re-checks interrupted history entries against the backend: an op
  /// whose result could not be confirmed at shutdown is promoted to
  /// `succeeded` when there is evidence (e.g. a `start` whose VM is now
  /// Name-keyed backend calls append `.conf` and resolve only
  /// against the primary working dir — translate a stored VM name to
  /// its pool conf stem (STO-04); falls back to the bare name.
  String _opTarget(String vm) {
    final conf = ref.read(vmConfPathForProvider(vm));
    return conf == null ? vm : p.withoutExtension(conf);
  }

  /// running, a `stop` whose VM is stopped). Entries without evidence
  /// stay `interrupted` — they are never silently marked failed.
  Future<void> reconcile() async {
    final pending = [
      for (final e in state.history)
        if (e.status == OperationStatus.interrupted) e,
    ];
    if (pending.isEmpty) return;
    // Reconcile runs right after restore — the pool index may still
    // be loading, which would resolve pooled VMs against the primary
    // dir only. Warm it so _opTarget sees the extra pools.
    try {
      await ref.read(libraryPoolsProvider.future);
    } catch (_) {
      // Pool index unavailable — fall back to bare-name resolution.
    }
    final backend = ref.read(backendProvider);
    var changed = false;
    final history = [...state.history];
    for (final entry in pending) {
      try {
        // Definitive path: the backend async-operation registry knows
        // the real outcome for ops whose operationId we recorded.
        OperationStatus? resolved;
        final opId = entry.backendOperationId;
        if (opId != null) {
          final op = await backend.operationStatus(
            _opTarget(entry.target),
            opId,
          );
          resolved = switch ('${op?.state}') {
            'completed' || 'succeeded' => OperationStatus.succeeded,
            'failed' => OperationStatus.failed,
            'cancelled' => OperationStatus.cancelled,
            _ => null, // running/queued/unknown: keep interrupted
          };
        }
        if (resolved == null) {
          final vm = await backend.inspectVirtualMachine(
            _opTarget(entry.target),
          );
          final vmState = '${vm.state}';
          resolved = switch (entry.kind) {
            OperationKind.start when vmState == 'running' =>
              OperationStatus.succeeded,
            OperationKind.stop || OperationKind.delete
                when vmState == 'stopped' || vmState == 'missing' =>
              OperationStatus.succeeded,
            _ => null,
          };
        }
        if (resolved != null) {
          history[history.indexOf(entry)] = OperationHistoryEntry(
            id: entry.id,
            kind: entry.kind,
            target: entry.target,
            startedAt: entry.startedAt,
            completedAt: entry.completedAt,
            status: resolved,
            message: entry.message,
            failureCode: entry.failureCode,
            retryable: entry.retryable,
            retrySpec: entry.retrySpec,
            retryOf: entry.retryOf,
            backendOperationId: entry.backendOperationId,
          );
          changed = true;
        }
      } catch (_) {
        // Backend unavailable or VM gone: keep interrupted.
      }
    }
    if (!changed || !ref.mounted) return;
    state = ActivityState(
      active: state.active,
      history: history,
      degradedStreams: state.degradedStreams,
    );
    unawaitedLogged(_persist(), AppLog.preferences, 'persist activity');
  }

  OperationHistoryEntry? _decode(String raw) {
    try {
      final json = jsonDecode(raw);
      return json is Map<String, dynamic>
          ? OperationHistoryEntry.fromJson(json)
          : null;
    } catch (_) {
      return null;
    }
  }

  /// Registers a new operation and returns it. [onCancel] is invoked by
  /// [cancel] — the owner decides how to stop its process.
  AppOperation start(
    OperationKind kind,
    String target, {
    Future<void> Function()? onCancel,
    RetrySpec? retrySpec,
    String? retryOf,
    // Conf stem (path without `.conf`) of the VM owning the op when
    // [target] is only a display label — lets the op-watch subscribe
    // to the right journal for pooled VMs (STO-04).
    String? opTarget,
    // Testability seam: fixtures stamp a fixed instant so golden
    // captures render a stable 'Started' timestamp.
    DateTime? at,
  }) {
    final op = AppOperation(
      id: '${DateTime.now().microsecondsSinceEpoch}-${_seq++}',
      kind: kind,
      target: target,
      startedAt: at ?? clock.now(),
      onCancel: onCancel,
      retrySpec: retrySpec,
      retryOf: retryOf,
    );
    state = ActivityState(
      active: [op, ...state.active],
      history: state.history,
      degradedStreams: state.degradedStreams,
    );
    unawaitedLogged(_persistActive(), AppLog.preferences, 'persist active ops');
    // Push stream: op-state events keep this op's progress live
    // without any --op-list polling.
    startOperationWatch(target, opTarget: opTarget);
    return op;
  }

  /// The action receives the registered operation so backends can
  /// attach late metadata (e.g. the envelope `meta.operationId`).
  Future<T> run<T>(
    OperationKind kind,
    String target,
    Future<T> Function(AppOperation operation) action, {
    RetrySpec? retrySpec,
    String? retryOf,
    Future<void> Function()? onCancel,
    String? opTarget,
  }) async {
    final operation = start(
      kind,
      target,
      onCancel: onCancel,
      retrySpec: retrySpec,
      retryOf: retryOf,
      opTarget: opTarget,
    );
    // The op was registered in `queued` — mark it running now that the
    // work actually begins, so the UI never shows a stale queue state.
    update(operation, const OperationState.running());
    try {
      final result = await action(operation);
      if (result is ProcResult) {
        final raw = '${result.stdout}\n${result.stderr}'.trim();
        final output = raw.length > 65536
            ? raw.substring(raw.length - 65536)
            : raw;
        update(
          operation,
          result.exitCode == 0
              ? const OperationState.succeeded(null)
              : OperationState.failed(
                  code: 'backend.exit_${result.exitCode}',
                  message: output,
                ),
          output: output,
        );
      } else if (result is Result<Object?>) {
        // Use-case Results (StartVm/StopVm/...) carry typed errors —
        // an Err must land in history as failed, not as a silent
        // success (chaos pass, VISTA-040).
        update(operation, switch (result) {
          Err(:final failure) => OperationState.failed(
            code: failure.code,
            message: failure.message,
          ),
          _ => const OperationState.succeeded(null),
        });
      } else {
        // Structured (runVmJson) results: reaching this point means the
        // envelope said success — failures always arrive as AppFailure.
        update(operation, const OperationState.succeeded(null));
      }
      return result;
    } on AppFailure catch (failure) {
      // Typed failures keep their stable code and retry policy instead
      // of being flattened into an opaque exception string. A user
      // cancellation is not a failure — record it as cancelled.
      update(
        operation,
        failure.kind == AppFailureKind.cancelled
            ? const OperationState.cancelled()
            : OperationState.failed(
                code: failure.code,
                message: failure.userMessage,
                retryable: failure.retryable,
              ),
      );
      rethrow;
    } catch (error) {
      update(
        operation,
        // QGUI-P0-035/038: an untyped exception must not leak its raw
        // text into the user-facing message — the record carries the
        // presented classification (identity-localized here; the
        // caller that catches the rethrow re-presents fully localized
        // anyway) and the raw detail moves to the output channel,
        // which is exactly where the detail view surfaces it.
        OperationState.failed(
          code: 'backend.exception',
          message: appFailurePresenter.present(error).userMessage,
        ),
        output: '$error',
      );
      rethrow;
    }
  }

  /// True while any tracked operation still occupies [target]
  /// (queued/running/paused/cancelling). Callers use it to refuse a
  /// second op on the same VM instead of interleaving backend
  /// invocations (QGUI-X-003).
  bool isBusyOn(String target) =>
      state.active.any((op) => op.target == target && op.state.isBusy);

  /// Subscribes to the backend's push stream (`--op-watch`) so live
  /// ops update without polling op-list. Events carry the op state
  /// file; we map them onto the matching in-flight AppOperation.
  ///
  /// ACT-002: one subscription per target (the old single `_watchSub`
  /// meant only the first VM ever got push updates), plus an explicit
  /// degraded state — a dead stream pauses live progress but never
  /// the ops themselves, which still complete via their futures.
  final Map<String, StreamSubscription<OperationEntry>> _watchSubs = {};
  final Map<String, Timer> _watchRetryTimers = {};

  /// QGUI-P1-065 auto-retry: per-kind re-dispatchers registered by the
  /// flows that own them (downloads re-enter their own funnel). Kinds
  /// without a dispatcher fall back to the central VM-action [retry].
  final _retryDispatchers =
      <OperationKind, void Function(OperationHistoryEntry)>{};
  final Map<String, Timer> _autoRetryTimers = {};

  /// Registers the re-entry point auto-retry uses for [kind]. Flows
  /// with structured retry parameters (downloads) must re-enter their
  /// own funnel — the generic VM-action path cannot rebuild them.
  void registerRetryDispatcher(
    OperationKind kind,
    void Function(OperationHistoryEntry) dispatcher,
  ) => _retryDispatchers[kind] = dispatcher;
  final Map<String, int> _watchAttempts = {};

  /// Display-target → conf stem for ops whose [AppOperation.target]
  /// is a label rather than a VM name — the watch subscribes to the
  /// stem's journal, not a `'$label.conf'` that cannot exist.
  final Map<String, String> _watchBackendTargets = {};

  /// Retry backoff base (× attempt number). Public so tests can shrink
  /// it — production keeps the 2s default.
  Duration watchRetryDelay = const Duration(seconds: 2);

  /// Auto-retry backoff base (× attempt number) — same test-seam
  /// contract as [watchRetryDelay].
  Duration autoRetryDelay = const Duration(seconds: 5);

  /// Live backend op-watch subscriptions — the app-owned subscription
  /// surface the P1-074 metrics report. Framework-internal listener
  /// counts are not exposed by Riverpod; these are the subscriptions
  /// quickgui itself creates and is therefore responsible for.
  int get activeWatchCount => _watchSubs.length;

  bool _hasActiveOpsFor(String target) =>
      state.active.any((op) => op.target == target);

  /// Registers interest in [target]'s op stream — called when an op
  /// starts. A new registration begins a fresh watch episode: the
  /// retry budget resets and any degraded mark clears (the next data
  /// event re-proves health; the first failure re-marks it).
  void startOperationWatch(String target, {String? opTarget}) {
    if (opTarget != null) {
      _watchBackendTargets[target] = opTarget;
    } else {
      _watchBackendTargets.remove(target);
    }
    _watchAttempts.remove(target);
    _watchRetryTimers.remove(target)?.cancel();
    _setWatchDegraded(target, degraded: false);
    _subscribeWatch(target);
  }

  /// Updates progress/state of an in-flight operation.
  void update(
    AppOperation op,
    OperationState<Object?> next, {
    String? output,
    // Testability seam: fixtures stamp a fixed instant so golden
    // captures render a stable 'completed' timestamp.
    DateTime? at,
  }) {
    if (op.isTerminal) return;
    op.state = next;
    if (output != null) op.output = output;
    if (next.isTerminal) {
      op.completedAt = at ?? clock.now();
      final status = switch (next) {
        OperationSucceeded() => OperationStatus.succeeded,
        OperationCancelled() => OperationStatus.cancelled,
        OperationFailed() => OperationStatus.failed,
        OperationInterrupted() => OperationStatus.interrupted,
        _ => OperationStatus.failed,
      };
      final message = switch (next) {
        OperationFailed(:final message) => message,
        _ => op.output,
      };
      final retryable = switch (next) {
        OperationFailed(:final retryable) => retryable,
        _ => false,
      };
      final newEntry = OperationHistoryEntry(
        id: op.id,
        kind: op.kind,
        target: op.target,
        startedAt: op.startedAt,
        completedAt: op.completedAt!,
        status: status,
        message: message,
        failureCode: switch (next) {
          OperationFailed(:final code) => code,
          _ => null,
        },
        retryable: retryable,
        retrySpec: op.retrySpec,
        retryOf: op.retryOf,
        backendOperationId: op.backendOperationId,
        lifecycle: OperationLifecycle.forStatus(status, retryable: retryable),
      );
      // QG-013: identical failures burst when e.g. a reconnect loop
      // keeps failing — merge them into one entry with a counter
      // instead of flooding the list.
      final deduped = _mergeDuplicateFailure(state.history, newEntry);
      state = ActivityState(
        active: state.active.where((o) => o.id != op.id).toList(),
        history: _boundedHistory(deduped ?? [newEntry, ...state.history]),
        degradedStreams: state.degradedStreams,
      );
      // P0-031: a completed retry attempt reconciles the failure it
      // came from — success marks the original recovered; any other
      // outcome returns it to needing attention. Generic over every
      // kind: retries dispatched outside the central VM-action path
      // (e.g. downloads re-entering their own flow) converge here.
      if (op.retryOf != null) {
        final original = state.history
            .where((e) => e.id == op.retryOf)
            .firstOrNull;
        if (original != null) {
          setLifecycle(
            original,
            status == OperationStatus.succeeded
                ? OperationLifecycle.recovered
                : OperationLifecycle.forStatus(
                    original.status,
                    retryable: original.retryable,
                  ),
          );
        }
      }
      // QGUI-P1-065: auto-retry evaluation happens once the entry is
      // in history — the policy reads preferences and chain depth, so
      // it must run after the state mutation, never before.
      if (next is OperationFailed) _maybeAutoRetry(newEntry);
      _maybeTeardownWatch(op.target);
      unawaitedLogged(_persist(), AppLog.preferences, 'persist activity');
    } else {
      // New list instance so Riverpod notifies listeners.
      state = ActivityState(
        active: [...state.active],
        history: state.history,
        degradedStreams: state.degradedStreams,
      );
    }
  }

  /// Records a short-lived backend action (start/stop/snapshot...) as a
  /// history entry directly — these do not need a live operation tile.
  void record(
    OperationKind kind,
    String target, {
    required bool success,
    String message = '',
    String? failureCode,
    bool retryable = false,
    RetrySpec? retrySpec,
    String? retryOf,
  }) {
    final now = clock.now();
    state = ActivityState(
      active: state.active,
      degradedStreams: state.degradedStreams,
      history: _boundedHistory([
        OperationHistoryEntry(
          id: '${now.microsecondsSinceEpoch}-${_seq++}',
          kind: kind,
          target: target,
          startedAt: now,
          completedAt: now,
          status: success ? OperationStatus.succeeded : OperationStatus.failed,
          message: message,
          failureCode: failureCode,
          retryable: retryable,
          retrySpec: retrySpec,
          retryOf: retryOf,
        ),
        ...state.history,
      ]),
    );
    unawaitedLogged(_persist(), AppLog.preferences, 'persist activity');
  }

  /// Sets the failure lifecycle on a persisted entry (QG-013) —
  /// acknowledge a warning, ignore a stale failure, etc.
  void setLifecycle(OperationHistoryEntry entry, OperationLifecycle lifecycle) {
    final idx = state.history.indexWhere(
      (e) => entry.id != null ? e.id == entry.id : identical(e, entry),
    );
    if (idx < 0) return;
    final history = [...state.history];
    history[idx] = history[idx].copyWith(lifecycle: lifecycle);
    state = ActivityState(
      active: state.active,
      history: history,
      degradedStreams: state.degradedStreams,
    );
    unawaitedLogged(_persist(), AppLog.preferences, 'persist activity');
  }

  /// Acknowledge a failure that requires action — keeps it visible in
  /// history but out of the "requires action" filter.
  void acknowledge(OperationHistoryEntry entry) =>
      setLifecycle(entry, OperationLifecycle.acknowledged);

  /// Dismiss a failure without acting on it.
  void ignore(OperationHistoryEntry entry) =>
      setLifecycle(entry, OperationLifecycle.ignored);

  /// 1-based attempt number of [entry] within its retry chain — the
  /// original attempt is 1, each retry +1 (QG-015).
  int attemptNumber(OperationHistoryEntry entry) {
    var depth = 1;
    var cursor = entry;
    final seen = <String>{};
    while (cursor.retryOf != null && seen.add(cursor.retryOf!)) {
      final parent = state.history
          .where((e) => e.id == cursor.retryOf)
          .firstOrNull;
      if (parent == null) break;
      cursor = parent;
      depth++;
    }
    return depth;
  }

  /// True when a retry for [entry] (or for the same target+kind) is
  /// already in flight — prevents duplicate concurrent retries
  /// (QG-015).
  bool retryInFlight(OperationHistoryEntry entry) => state.active.any(
    (op) =>
        op.retryOf == entry.id ||
        (op.kind == entry.kind && op.target == entry.target),
  );

  /// Marks an in-flight operation as interrupted — the outcome could
  /// not be confirmed (backend lost, process orphaned, app closing).
  /// Distinct from `failed`: reconciliation or a safe retry may still
  /// determine the real result.
  void markInterrupted(AppOperation op) {
    update(op, const OperationState.interrupted());
  }

  /// QGUI-P1-065: schedules an automatic retry when the policy allows
  /// it. The gate is deliberately strict, in order:
  /// - the user opted in (off by default — unattended retries are an
  ///   explicit choice, never a surprise);
  /// - the failure is retryable and its spec declares `idempotent`:
  ///   repeating must never add harm, so deletes, clones, resizes and
  ///   snapshot work never qualify regardless of the setting;
  /// - the chain is within the attempts budget;
  /// - no retry is already in flight for the same target.
  void _maybeAutoRetry(OperationHistoryEntry entry) {
    try {
      final spec = entry.retrySpec;
      if (!entry.retryable || spec == null) return;
      if (!spec.idempotent || spec.regeneratesPlan) return;
      if (entry.status != OperationStatus.failed) return;
      final prefs = ref.read(uiPreferencesProvider);
      if (!prefs.autoRetryEnabled) return;
      if (attemptNumber(entry) >= prefs.autoRetryAttempts) return;
      // A child in the history means the chain already continued —
      // the user retried manually inside the backoff window, or an
      // earlier timer fired. The child's own failure (if any) carries
      // the next attempt; firing here too would fork the chain into
      // two racing retry series that drain the budget twice and
      // repeat operations redundantly.
      if (state.history.any((e) => e.retryOf == entry.id)) return;
      if (retryInFlight(entry)) return;
      // Linear backoff — attempt 1 retries after 5 s, attempt 2 after
      // 10 s. The timer revalidates everything on firing: the user may
      // have acknowledged, ignored or manually retried in between.
      // Entries restored from old journals can lack an id — they
      // cannot be scheduled, which is correct: auto-retry applies to
      // fresh failures, never to resurrected history.
      final entryId = entry.id;
      if (entryId == null) return;
      final delay = autoRetryDelay * attemptNumber(entry);
      _autoRetryTimers[entryId]?.cancel();
      _autoRetryTimers[entryId] = Timer(
        delay,
        () => _dispatchAutoRetry(entryId),
      );
    } catch (_) {
      // Auto-retry is a best-effort convenience over the manual path —
      // a policy evaluation failure must never break the failure
      // recording it hooks into.
    }
  }

  void _dispatchAutoRetry(String entryId) {
    _autoRetryTimers.remove(entryId);
    try {
      final entry = state.history.where((e) => e.id == entryId).firstOrNull;
      if (entry == null) return;
      if (!entry.retryable || entry.status != OperationStatus.failed) return;
      // The user acted on the failure meanwhile — acknowledge, ignore
      // and manual retry all move it out of requiresAction, and all of
      // them mean "stop retrying automatically".
      if (entry.lifecycle != OperationLifecycle.requiresAction) return;
      // The policy is re-read at fire time, not inherited from the
      // scheduling moment: turning the feature off — or shrinking the
      // attempts budget below this chain's depth — must stop pending
      // timers too, or the setting lies to the user.
      final prefs = ref.read(uiPreferencesProvider);
      if (!prefs.autoRetryEnabled) return;
      if (attemptNumber(entry) >= prefs.autoRetryAttempts) return;
      // A child in the history means the chain already continued —
      // the user retried manually inside the backoff window, or an
      // earlier timer fired. The child's own failure (if any) carries
      // the next attempt; firing here too would fork the chain into
      // two racing retry series that drain the budget twice and
      // repeat operations redundantly.
      if (state.history.any((e) => e.retryOf == entry.id)) return;
      if (retryInFlight(entry)) return;
      final dispatcher = _retryDispatchers[entry.kind];
      if (dispatcher != null) {
        dispatcher(entry);
      } else {
        unawaited(retry(entry));
      }
    } catch (_) {}
  }

  /// Re-dispatches a failed operation from its typed [RetrySpec],
  /// linking the new attempt to the original entry.
  ///
  /// Specs with `regeneratesPlan` are refused here — destructive
  /// retries must rebuild a fresh plan (e.g. `DeleteVm.plan`) and be
  /// confirmed again before a spec without `planId` can run.
  Future<ProcResult> retry(OperationHistoryEntry entry) async {
    final spec = entry.retrySpec;
    if (spec == null || !entry.retryable || spec.regeneratesPlan) {
      throw StateError('${entry.kind.wire} ${entry.target} is not retryable');
    }
    // QG-015: never dispatch a second concurrent retry for the same
    // failure — the activity list would show two identical in-flight
    // ops racing on the same target.
    if (retryInFlight(entry)) {
      throw StateError(
        '${entry.kind.wire} ${entry.target} already has an '
        'operation in flight',
      );
    }
    setLifecycle(entry, OperationLifecycle.retrying);
    try {
      final result = await run(
        entry.kind,
        entry.target,
        (op) => runVmActionOrLegacy(
          ref.read(backendProvider),
          spec.command,
          spec.arguments,
        ),
        retrySpec: spec,
        retryOf: entry.id,
      );
      if (result.exitCode == 0) {
        setLifecycle(entry, OperationLifecycle.recovered);
      } else {
        // The retry ran but the backend still failed — its own
        // history entry records the outcome; the original failure
        // goes back to needing attention.
        setLifecycle(
          entry,
          OperationLifecycle.forStatus(
            entry.status,
            retryable: entry.retryable,
          ),
        );
      }
      return result;
    } catch (_) {
      // The failed attempt produced its own history entry; the
      // original returns to its natural lifecycle so the "requires
      // action" filter reflects reality again.
      setLifecycle(
        entry,
        OperationLifecycle.forStatus(entry.status, retryable: entry.retryable),
      );
      rethrow;
    }
  }

  /// Removes a finished op from the active list without recording it.
  void dismiss(AppOperation op) {
    state = ActivityState(
      active: state.active.where((o) => o.id != op.id).toList(),
      history: state.history,
      degradedStreams: state.degradedStreams,
    );
    _maybeTeardownWatch(op.target);
    unawaitedLogged(_persistActive(), AppLog.preferences, 'persist active ops');
  }

  Future<void> cancel(AppOperation op) async {
    final onCancel = op.onCancel;
    // `cancelling` is not terminal — without this guard a repeated
    // cancel re-invokes onCancel, and completer-based cancellers
    // (e.g. the tracked backend's cancel signal) throw on the second
    // complete().
    if (onCancel == null ||
        op.isTerminal ||
        op.state is OperationCancelling<Object?>) {
      return;
    }
    update(op, const OperationState.cancelling());
    await onCancel();
  }

  void clearHistory() {
    state = ActivityState(
      active: state.active,
      degradedStreams: state.degradedStreams,
    );
    unawaitedLogged(_persist(), AppLog.preferences, 'persist activity');
  }
}

/// The activity centre state (active ops + bounded history).
final activityProvider = NotifierProvider<ActivityController, ActivityState>(
  ActivityController.new,
);

/// Convenience count of in-flight operations for the shell badge.
final runningOperationsProvider = Provider<int>(
  (ref) => ref.watch(activityProvider).runningCount,
);

/// The in-flight operation occupying `target`, if any — lets list rows
/// show their own busy state instead of a global "app busy" flag
/// (MACH-03).
final Provider<AppOperation?> Function(String) busyOperationProvider =
    Provider.family<AppOperation?, String>(
      (ref, target) => ref
          .watch(activityProvider)
          .active
          .where((op) => op.target == target && op.state.isBusy)
          .firstOrNull,
    );

/// History entries filtered to a single VM/entity target.
final Provider<List<OperationHistoryEntry>> Function(String)
activityForProvider = Provider.family<List<OperationHistoryEntry>, String>(
  (ref, target) => ref
      .watch(activityProvider)
      .history
      .where((e) => e.target == target)
      .toList(),
);
