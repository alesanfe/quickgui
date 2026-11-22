import 'dart:async';
import 'dart:convert';

import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/machines/application/structured_or_legacy.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/models/operation_state.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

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
    now: DateTime.now(),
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

  @override
  ActivityState build() {
    ref.onDispose(_disposeWatches);
    unawaitedLogged(_restore(), AppLog.preferences, 'restore activity');
    return const ActivityState();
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
            kind: e.kind,
            target: e.target,
            startedAt: e.startedAt,
            completedAt: e.completedAt,
            status: OperationStatus.interrupted,
            message: e.message,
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
  /// running, a `stop` whose VM is stopped). Entries without evidence
  /// stay `interrupted` — they are never silently marked failed.
  Future<void> reconcile() async {
    final pending = [
      for (final e in state.history)
        if (e.status == OperationStatus.interrupted) e,
    ];
    if (pending.isEmpty) return;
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
          final op = await backend.operationStatus(entry.target, opId);
          resolved = switch ('${op?.state}') {
            'completed' || 'succeeded' => OperationStatus.succeeded,
            'failed' => OperationStatus.failed,
            'cancelled' => OperationStatus.cancelled,
            _ => null, // running/queued/unknown: keep interrupted
          };
        }
        if (resolved == null) {
          final vm = await backend.inspectVirtualMachine(entry.target);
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
  }) {
    final op = AppOperation(
      id: '${DateTime.now().microsecondsSinceEpoch}-${_seq++}',
      kind: kind,
      target: target,
      startedAt: DateTime.now(),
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
    startOperationWatch(target);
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
  }) async {
    final operation = start(
      kind,
      target,
      onCancel: onCancel,
      retrySpec: retrySpec,
      retryOf: retryOf,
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
        OperationState.failed(code: 'backend.exception', message: '$error'),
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
  final Map<String, int> _watchAttempts = {};
  static const _maxWatchAttempts = 3;

  /// Retry backoff base (× attempt number). Public so tests can shrink
  /// it — production keeps the 2s default.
  Duration watchRetryDelay = const Duration(seconds: 2);

  bool _hasActiveOpsFor(String target) =>
      state.active.any((op) => op.target == target);

  /// Registers interest in [target]'s op stream — called when an op
  /// starts. A new registration begins a fresh watch episode: the
  /// retry budget resets and any degraded mark clears (the next data
  /// event re-proves health; the first failure re-marks it).
  void startOperationWatch(String target) {
    _watchAttempts.remove(target);
    _watchRetryTimers.remove(target)?.cancel();
    _setWatchDegraded(target, degraded: false);
    _subscribeWatch(target);
  }

  void _subscribeWatch(String target) {
    if (_watchSubs.containsKey(target)) return;
    _watchSubs[target] = ref
        .read(backendProvider)
        .watchOperations(target)
        .listen(
          (opState) {
            _watchAttempts[target] = 0;
            _setWatchDegraded(target, degraded: false);
            final opId = opState.operationId;
            final progress = opState.progress;
            final st = opState.state;
            for (final op in state.active) {
              if (op.backendOperationId != opId) continue;
              if (st == 'completed' || st == 'failed' || st == 'cancelled') {
                update(op, switch (st) {
                  'completed' => const OperationSucceeded<Object?>(null),
                  'cancelled' => const OperationCancelled(),
                  _ => OperationFailed(
                    code: 'backend.op_failed',
                    message: 'op failed: ${opState.error ?? 'unknown'}',
                  ),
                });
              } else if (progress is num) {
                op.state = OperationRunning(progress: progress / 100);
              }
            }
          },
          onError: (_) => _onWatchEnded(target),
          onDone: () => _onWatchEnded(target),
          cancelOnError: false,
        );
  }

  /// The stream ended (error or clean close) while ops may still be
  /// in flight. With nothing in flight there is nothing to watch —
  /// tear the state down entirely; otherwise mark degraded and retry
  /// with a bounded backoff.
  void _onWatchEnded(String target) {
    if (!ref.mounted) return;
    _watchSubs.remove(target);
    if (!_hasActiveOpsFor(target)) {
      _teardownWatchState(target);
      return;
    }
    _setWatchDegraded(target, degraded: true);
    _scheduleWatchRetry(target);
  }

  void _scheduleWatchRetry(String target) {
    final attempts = (_watchAttempts[target] ?? 0) + 1;
    _watchAttempts[target] = attempts;
    if (attempts > _maxWatchAttempts) return;
    _watchRetryTimers[target]?.cancel();
    _watchRetryTimers[target] = Timer(watchRetryDelay * attempts, () {
      _watchRetryTimers.remove(target);
      if (!ref.mounted ||
          _watchSubs.containsKey(target) ||
          !_hasActiveOpsFor(target)) {
        return;
      }
      _subscribeWatch(target);
    });
  }

  /// Drops every watch artifact for [target] once no in-flight op
  /// references it — the push process must not outlive its purpose.
  void _maybeTeardownWatch(String target) {
    if (_hasActiveOpsFor(target)) return;
    _teardownWatchState(target);
  }

  void _teardownWatchState(String target) {
    unawaited(_watchSubs.remove(target)?.cancel() ?? Future.value());
    _watchRetryTimers.remove(target)?.cancel();
    _watchAttempts.remove(target);
    _setWatchDegraded(target, degraded: false);
  }

  void _setWatchDegraded(String target, {required bool degraded}) {
    if (!ref.mounted) return;
    final has = state.degradedStreams.contains(target);
    if (degraded == has) return;
    final next = {...state.degradedStreams};
    if (degraded) {
      next.add(target);
    } else {
      next.remove(target);
    }
    state = ActivityState(
      active: state.active,
      history: state.history,
      degradedStreams: next,
    );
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
      op.completedAt = at ?? DateTime.now();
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
    final now = DateTime.now();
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

  /// Merges [newEntry] into an identical recent history entry when one
  /// exists — same kind/target/status/failureCode within the dedupe
  /// window — bumping its counter and timestamp. Returns the merged
  /// history, or null when [newEntry] is unique (QG-013).
  List<OperationHistoryEntry>? _mergeDuplicateFailure(
    List<OperationHistoryEntry> history,
    OperationHistoryEntry newEntry,
  ) {
    if (newEntry.status != OperationStatus.failed) return null;
    // Retry attempts are distinct events — never merge them away, the
    // attempt lineage (retryOf) must stay visible (QG-015).
    if (newEntry.retryOf != null) return null;
    for (var i = 0; i < history.length && i < 10; i++) {
      final e = history[i];
      if (!e.sameFailureAs(newEntry)) continue;
      if (newEntry.completedAt.difference(e.completedAt).inMinutes.abs() > 5) {
        continue;
      }
      final merged = [...history];
      merged[i] = e.copyWith(
        occurrences: e.occurrences + 1,
        completedAt: newEntry.completedAt,
      );
      return merged;
    }
    return null;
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
    if (onCancel == null || op.isTerminal) return;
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

  Future<void> _persist() async {
    final prefs = ref.read(preferencesRepositoryProvider);
    await prefs.set(prefActivityHistory, [
      for (final e in _boundedHistory(state.history)) jsonEncode(e.toJson()),
    ]);
    await _persistActive();
  }

  Future<void> _persistActive() async {
    final prefs = ref.read(preferencesRepositoryProvider);
    final now = DateTime.now();
    await prefs.set(prefActiveOperations, [
      for (final o in state.active)
        jsonEncode(
          OperationHistoryEntry(
            kind: o.kind,
            target: o.target,
            startedAt: o.startedAt,
            completedAt: now,
            status: OperationStatus.interrupted,
          ).toJson(),
        ),
    ]);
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
