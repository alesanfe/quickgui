// Per-target operation watch internals for the activity
// controller — same library (`part of` activity_providers),
// extension on ActivityController. Only private members live here:
// extension members are not visible to other libraries.
// `state`/`ref` are restricted on Notifier — extension code is not
// an instance member to the analyzer.
// ignore_for_file: invalid_use_of_visible_for_testing_member
// ignore_for_file: invalid_use_of_protected_member
part of 'activity_providers.dart';

// Watch retry budget — only the watch internals read it.
const _maxWatchAttempts = 3;

extension on ActivityController {
  void _subscribeWatch(String target) {
    if (_watchSubs.containsKey(target)) return;
    _watchSubs[target] = ref
        .read(backendProvider)
        .watchOperations(_watchBackendTargets[target] ?? _opTarget(target))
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
                // Route through update(): a bare field assignment
                // never reassigns `state`, so listeners were never
                // notified and live progress froze on screen.
                update(op, OperationRunning<Object?>(progress: progress / 100));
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
    _watchBackendTargets.remove(target);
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
}
