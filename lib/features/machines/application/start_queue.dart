import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/start_gate_check.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/application/start_vm.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/shared/models/operation_state.dart';

/// QGUI-P0-021 — the start queue. When admission control refuses a
/// start the user can choose to *wait* instead of cancelling: the
/// request is enqueued here and launched automatically once the gate
/// admits it. The backlog's "queue wait ≠ error" is the point of the
/// design — a queued start is a pending operation in the activity
/// centre (visible, positioned, cancellable), never a failure.
///
/// Processing is strict FIFO: the head entry is re-evaluated on every
/// tick and no later entry overtakes it — reprioritisation is the
/// user's explicit override for that. A head blocked on memory stays
/// queued even when the cap has room, because memory pressure is
/// exactly the condition the reserve exists for; it clears when other
/// guests stop, which the tick observes.
///
/// The queue is in-memory by design: entries are minute-scale waits,
/// and persisting them would resurrect stale intents after a restart
/// against a possibly changed host. Restart recovery (P1-033) already
/// marks the mirrored operations interrupted, which is the honest
/// outcome for a queue that did not survive.
class QueuedStart {
  const QueuedStart({
    required this.opId,
    required this.vmName,
    required this.confStem,
    required this.enqueuedAt,
    this.display,
  });

  /// Id of the activity-centre operation mirroring this entry —
  /// cancellation of that operation dequeues the start and vice versa.
  final String opId;
  final String vmName;

  /// Conf stem passed to [StartVm] (path without `.conf`).
  final String confStem;
  final DateTime enqueuedAt;

  /// Display override resolved at enqueue time — re-resolving at
  /// launch could silently start with a console the user did not
  /// pick when they confirmed the wait.
  final String? display;
}

class StartQueueController extends Notifier<List<QueuedStart>> {
  /// Tickle interval while the queue is non-empty. Deliberately
  /// modest: the evaluation is two cheap probes (inventory + memory)
  /// and only runs at all while at least one start is waiting —
  /// an empty queue costs zero polling (QGUI-P0-007).
  static const tickInterval = Duration(seconds: 5);

  Timer? _timer;
  var _processing = false;

  @override
  List<QueuedStart> build() {
    ref.onDispose(() => _timer?.cancel());
    return const [];
  }

  /// Enqueues a start for [vmName] and returns the activity operation
  /// mirroring it. The caller has already been told *why* the gate
  /// refused and the user chose to wait — enqueueing is never
  /// automatic, because an unexpected late start is worse than a
  /// visible refusal.
  AppOperation enqueue({
    required String vmName,
    required String confStem,
    String? display,
  }) {
    late AppOperation op;
    op = ref
        .read(activityProvider.notifier)
        .start(
          OperationKind.start,
          vmName,
          opTarget: confStem,
          onCancel: () async => dequeue(op.id),
        );
    state = [
      ...state,
      QueuedStart(
        opId: op.id,
        vmName: vmName,
        confStem: confStem,
        enqueuedAt: DateTime.now(),
        display: display,
      ),
    ];
    _refreshPositions();
    _ensureTimer();
    // Try immediately — capacity may have freed between the refusal
    // and the user's choice.
    unawaited(_process());
    return op;
  }

  /// Removes the entry mirroring [opId] and cancels its operation.
  /// No-op for unknown ids — cancellation racing a launch is decided
  /// in favour of the launch (the start then proceeds and the user
  /// stops the VM instead, which is the honest outcome of having
  /// been admitted).
  void dequeue(String opId) {
    final before = state.length;
    state = state.where((e) => e.opId != opId).toList();
    if (state.length == before) return;
    final op = _opById(opId);
    if (op != null && !op.isTerminal) {
      ref
          .read(activityProvider.notifier)
          .update(op, const OperationState.cancelled());
    }
    _refreshPositions();
  }

  /// Reprioritise: [delta] of -1 moves the entry one position earlier,
  /// +1 one later. Out-of-range moves clamp silently.
  void move(String opId, int delta) {
    final index = state.indexWhere((e) => e.opId == opId);
    if (index < 0) return;
    final target = (index + delta).clamp(0, state.length - 1);
    if (target == index) return;
    final entries = List.of(state);
    final entry = entries.removeAt(index);
    entries.insert(target, entry);
    state = entries;
    _refreshPositions();
  }

  /// 1-based position of the entry mirroring [opId], null when not
  /// queued. Surfaced in the activity row so "waiting" is concrete.
  int? positionOf(String opId) {
    final index = state.indexWhere((e) => e.opId == opId);
    return index < 0 ? null : index + 1;
  }

  AppOperation? _opById(String opId) {
    for (final op in ref.read(activityProvider).active) {
      if (op.id == opId) return op;
    }
    return null;
  }

  void _refreshPositions() {
    final notifier = ref.read(activityProvider.notifier);
    for (var i = 0; i < state.length; i++) {
      final op = _opById(state[i].opId);
      if (op == null || op.isTerminal) continue;
      notifier.update(
        op,
        const OperationState.queued(),
        output: 'Position ${i + 1} in the start queue',
      );
    }
  }

  /// Testability seam: the tick timer is wall-clock-paced, so tests
  /// drive processing explicitly instead of waiting seconds per pass.
  Future<void> processNow() => _process();

  void _ensureTimer() {
    if (_timer != null || state.isEmpty) return;
    _timer = Timer.periodic(tickInterval, (_) => unawaited(_process()));
  }

  Future<void> _process() async {
    if (_processing || state.isEmpty) {
      if (state.isEmpty) {
        _timer?.cancel();
        _timer = null;
      }
      return;
    }
    _processing = true;
    try {
      final head = state.first;
      final op = _opById(head.opId);
      if (op == null || op.isTerminal) {
        // The operation vanished or was completed out-of-band — drop
        // the mirror entry rather than blocking the queue forever.
        state = state.skip(1).toList();
        _refreshPositions();
        return;
      }
      // A machine that started by other means needs no admission —
      // the wait is over either way.
      final backend = ref.read(backendProvider);
      final gate = StartGateCheck(backend, ref.read(hostProbeProvider));
      bool alreadyRunning = false;
      bool exists = true;
      try {
        final inventory = await backend.listInventory();
        InventoryEntry? entry;
        for (final e in inventory.entries) {
          if (e.key == head.vmName || e.value.vm == head.vmName) {
            entry = e.value;
            break;
          }
        }
        alreadyRunning = entry?.state == 'running';
        exists = entry != null || alreadyRunning;
      } catch (_) {
        // Unreadable inventory degrades both checks below — the gate
        // treats unknown facts as permissive, never as refusal.
        exists = true;
      }
      if (!exists) {
        state = state.skip(1).toList();
        ref
            .read(activityProvider.notifier)
            .update(
              op,
              const OperationState.failed(
                code: 'vm.gone',
                message:
                    'The machine disappeared while waiting in the start queue.',
              ),
            );
        _refreshPositions();
        return;
      }
      if (alreadyRunning) {
        state = state.skip(1).toList();
        ref
            .read(activityProvider.notifier)
            .update(
              op,
              const OperationState.succeeded('already running'),
              output: 'The machine was already running — no start needed.',
            );
        _refreshPositions();
        return;
      }
      // Same hydration barrier as the interactive gate: a configured
      // cap read as the default because the load had not landed is a
      // silent wrong limit, not a safe one.
      await ref.read(uiPreferencesProvider.notifier).ensureLoaded();
      final limits = ref.read(uiPreferencesProvider);
      final decision = await gate.evaluate(
        head.vmName,
        maxRunning: limits.maxRunningVms,
        reserveMb: limits.hostRamReserveMb,
      );
      if (!decision.allowed) return; // stay queued — the tick retries
      // Admitted: leave the queue *before* launching so a slow launch
      // never double-fires on the next tick.
      state = state.skip(1).toList();
      ref
          .read(activityProvider.notifier)
          .update(op, const OperationState.running());
      final result = await StartVm(backend)(
        head.confStem,
        display: head.display,
      );
      final notifier = ref.read(activityProvider.notifier);
      switch (result) {
        case Ok():
          notifier.update(op, const OperationState.succeeded(null));
        case Err(:final failure):
          notifier.update(
            op,
            OperationState.failed(code: failure.code, message: failure.message),
          );
      }
    } finally {
      _processing = false;
      if (state.isEmpty) {
        _timer?.cancel();
        _timer = null;
      }
    }
  }
}

/// The start queue — ordered oldest-first; position is index + 1.
final startQueueProvider =
    NotifierProvider<StartQueueController, List<QueuedStart>>(
      StartQueueController.new,
    );
